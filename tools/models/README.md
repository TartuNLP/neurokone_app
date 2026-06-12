# Model conversion pipeline

Re-exports the Estonian FastSpeech2 + HiFi-GAN models from the original
TensorFlowTTS checkpoints so that:

- **No Flex/select-tf-ops anywhere.** The shipped `fastspeech2-est.tflite` was
  exported with `training=True` hardcoded on two `Dropout(0.5)` layers
  (`f0_dropout`/`energy_dropout` in the fork's `_inference`), which dragged the
  Flex delegate in for two `RandomUniform` nodes. **The dropout itself stays**:
  listening tests showed its noise functions as prosody texture (the clean
  `training=False` variant sounds flatter/monotone). Modern runtimes make it
  flex-free — TFLite has builtin `RANDOM_UNIFORM` since ~2.9 and ONNX has
  `RandomUniformLike`. Deterministic alternates are exported as
  `fastspeech2-est.det.*` for comparison; `02_export.py` hard-fails if either
  converter silently strips the randomness (tf2onnx has a dropout rewriter).
- **Single mel output.** The old model exposed 5 outputs; every platform read
  index 0, which was `mel_before` — the postnet was silently skipped in
  production. New models output only `mel` (= `mel_after`).
- **ONNX artifacts for the Apple extensions** (ONNX Runtime is the only
  maintained runtime on macOS; it also benchmarked ~5x faster than TFLite
  fp32 for FastSpeech2 on an M-series Mac).

## Setup

Python 3.11 (TF 2.15 ceiling). With conda:

```sh
conda create -y -p tools/models/.venv python=3.11
tools/models/.venv/bin/pip install -r tools/models/requirements.txt
```

External inputs (override paths via env `NEUROKONE_ORIGINALS` / `NEUROKONE_TFTTS`):

- `~/Downloads/Original_models/` — `fs2.v2_0-8k-bs10-200k.h5` + `.yml`,
  `hifigan-generator-…_balanced.h5` + `.yml`, `estonian_mapper.json`
- `~/Desktop/projects/tts/TensorFlowTTS` — the modified TensorFlowTTS 1.6.1
  fork (imported via PYTHONPATH; never modified by these scripts)

## Run (from `tools/models/`)

```sh
.venv/bin/python 01_inspect_tflite.py    # op census of the shipped models
.venv/bin/python 02_export.py            # checkpoints -> tflite (fp32+fp16) + onnx
.venv/bin/python 04_quantize_onnx.py     # onnx -> fp16 onnx   (--int8 for step-down)
.venv/bin/python 05_parity.py            # GATE 0: metrics + listening WAVs + RTF
```

`03_flexfree_fallback.py` is only for the day the checkpoints are lost:
flatbuffer surgery turning FlexRandomUniform into builtin RANDOM_UNIFORM on
the shipped model (keeps the stochastic behavior).

## Artifacts (out/) and where they ship

| Artifact | Destination | Notes |
|---|---|---|
| `fastspeech2-est.tflite` (64.6MB) | `assets/` (Android + Flutter) | flex-free fp32, drop select-tf-ops |
| `fastspeech2-est.fp16.onnx` (32.6MB) | `apple/Models/` | iOS/macOS extensions |
| `hifigan-est.v2.onnx` → fp16 (2.9MB) | `apple/Models/` | converted from the shipped v2 tflite |
| `fastspeech2-est.fp16.tflite` (32.4MB) | unused for now | Android size option later |
| shipped `hifigan-est.v2.tflite` | stays in `assets/` | already flex-free |

The provided HiFi-GAN checkpoint is a **v1**-architecture generator (~56MB
exported) and is NOT the checkpoint behind the shipped 3.9MB v2 asset; export
it with `02_export.py --with-v1-vocoder` only as a quality experiment.

## GATE 0

`05_parity.py` writes `out/parity_report.json` and `out/listen/*.wav`:

- Auto-gated: the SHIPPING stochastic model's cross-distance to the original
  must sit within 1.3x the original's own run-to-run noise floor (measured:
  within 1.0x on every test sentence — statistically the same draw
  distribution); exact conversion math on the deterministic alternates
  (tflite↔onnx pair <1e-3 MAE, measured ~5e-7; fp16 <2e-2, measured ~3e-4);
  vocoder tflite↔onnx SNR (>30dB; measured 79–114dB).
- fp16 duration rounding may shift one frame on very long sentences; those
  entries are flagged for the listening check instead of MAE-gated.
- Listening set: `s*__shipped.wav` (old model incl. its output-0/postnet bug)
  vs `s*__new_stoch.wav` (SHIPPING: fp16 onnx) vs `s*__new_det.wav` (the
  flatter deterministic reference). `postnet_skip_mae` quantifies the old
  output-0 bug.

Cross-platform invariants asserted here: 44-symbol table and speaker order
must match `estonian_mapper.json` (see CLAUDE.md).
