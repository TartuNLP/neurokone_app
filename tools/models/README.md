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
  fp32 for FastSpeech2 on an M-series Mac). Since 2026-12 the extensions ship
  an **int8 FastSpeech2 + fp32 vocoder**: fp16 saved no memory (ONNX
  Runtime's CPU EP upcasts fp16 weights to fp32 at load) and loaded ~2x slower.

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
.venv/bin/python 02_export.py            # checkpoints -> tflite (fp32+fp16+int8) + onnx
PYTHONPATH=<dir with sympy> .venv/bin/python 04_quantize_onnx.py   # onnx -> int8 FS2 (shipping) + fp16 refs
.venv/bin/python 05_parity.py            # GATE 0: metrics + listening WAVs + RTF
```

`03_flexfree_fallback.py` is only for the day the checkpoints are lost:
flatbuffer surgery turning FlexRandomUniform into builtin RANDOM_UNIFORM on
the shipped model (keeps the stochastic behavior).

## Artifacts (out/) and where they ship

| Artifact | Destination | Notes |
|---|---|---|
| `fastspeech2-est.int8.tflite` (16.5MB) | `assets/fastspeech2-est.tflite` (Android + Flutter in-app, **copied under the fp32 name**) | flex-free, dynamic-range int8 weights; see "TFLite int8" below |
| `fastspeech2-est.tflite` (64.6MB) | reference only (shipped until 2026-12) | flex-free fp32, the parity baseline |
| `fastspeech2-est.int8.onnx` (18.4MB) | `apple/Models/` | iOS/macOS extensions. Dynamic int8 (`quantize_dynamic`, per-channel, MatMul+Conv only); keeps the stochastic dropout |
| `hifigan-est.v2.onnx` (4.8MB, fp32) | `apple/Models/` | converted from the shipped v2 tflite; never int8'd (GAN vocoder) |
| `fastspeech2-est.det.int8.onnx` | parity only | deterministic twin for the int8 gate |
| `fastspeech2-est.fp16.onnx` (32.6MB), `hifigan-est.v2.fp16.onnx` (2.9MB) | unused since 2026-12 | shipped in 1.9.2–1.9.3; parity references now |
| `fastspeech2-est.fp16.tflite` (32.4MB) | unused | superseded by int8 |
| shipped `hifigan-est.v2.tflite` | stays in `assets/` | already flex-free; **never int8 the vocoder** |

The int8 FastSpeech2 keeps the asset filename on purpose: the Dart path loads
`assets/fastspeech2-est.tflite` by name, and `_copyModel` in `lib/synth/tts.dart`
refreshes the Android engine's copy when the size differs (64,630,540 →
16,525,992 bytes), so upgraders get the new model without leaving a stale 65 MB
file behind.

Measured 2026-12 (ORT 1.26, M-series Mac, `phys_footprint` of fresh
processes): fp16 FS2 + fp16 vocoder with default session options = 75–98MB
after load, 102–141MB peak while speaking; int8 FS2 + fp32 vocoder with the
CPU memory arena and memory pattern off (as `apple/Shared/OrtModel.swift`
now sets them) = ~48MB after load, 57–60MB peak, and loads in ~255 vs ~510ms.
int8 runs FastSpeech2 ~2–3x slower than fp32 (RTF ~0.009 vs ~0.003 here),
which is still far below the vocoder's cost.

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
- int8 (Apple shipping): the deterministic int8 twin vs deterministic fp32,
  compared by **DTW-aligned mel MAE** (path within ±8 frames of the
  diagonal; int8 rounding can move a phone boundary, after which frame-wise
  MAE is meaningless). Must be **below** the fp32 stochastic model's own
  run-to-run floor in the same metric (mean of 4 draw pairs), with a length
  shift of ≤3 frames. Measured: 0.021–0.040 (mean 0.027) vs floors
  0.042–0.062 (mean 0.053); shifts of 1–3 frames on 3 of 8 sentences.
- TFLite int8 (shipping on Android + Flutter): det int8 vs det fp32 tflite,
  DTW-aligned mel MAE (band ±8 frames) must sit below the fp32 stochastic
  tflite model's own run-to-run floor (mean of 4 draw pairs); no phone's
  duration may move by more than 1 frame (11.6 ms — dynamic-range int8 flips
  a few phones by one frame, e.g. 4 phones on s3), and the total length shift
  must stay ≤5 frames so a systematic tempo drift still fails. The report
  lists how many phones changed duration and by how much (`tflite_durations`
  reads the length regulator's int32 input).
- Listening set: `s*__shipped.wav` (old model incl. its output-0/postnet bug)
  vs `s*__new_stoch.wav` (SHIPPING on Apple: stochastic int8 onnx + fp32
  vocoder) vs `s*__new_det.wav` (the flatter deterministic reference).
  `postnet_skip_mae` quantifies the old output-0 bug. Android/Flutter A/B:
  `s*__android_fp32.wav` vs `s*__android_int8.wav` (stochastic FS2 tflite +
  the v2 tflite vocoder).

Cross-platform invariants asserted here: 44-symbol table and speaker order
must match `estonian_mapper.json` (see CLAUDE.md).

## TFLite int8 (Android + Flutter in-app, 2026-12)

`02_export.py` writes `fastspeech2-est.int8.tflite` (+ `.det` twin) with
`optimizations=[Optimize.DEFAULT]` and **no** representative dataset, i.e.
dynamic-range ("hybrid") quantization: weights int8 (per-channel for the 25
CONV_2D, per-tensor for the small FULLY_CONNECTED), activations quantized per
call inside the builtin kernels, model I/O still float32. It asserts: input
order = contract, the builtin RANDOM_UNIFORM dropout survives (stochastic run
differs, `.det` doesn't), builtin ops only, and at most 5% of the int8 weight
bytes go through DEQUANTIZE (today 0.5 of 16.1 MB: the position-embedding
table, expanded to float32 once at load). The legacy (TOCO) quantizer gives
byte-for-byte the same accuracy; per-tensor conv weights are worse.

Parity (05_parity.py, this Mac, TF 2.15): DTW mel MAE int8 vs fp32
0.016–0.028 (mean 0.020) against a stochastic floor of 0.042–0.069 (mean
0.056), worst ratio 0.52. Length shifts [0,1,0,**4**,3,0,0,1] frames: every
changed phone moved by exactly ±1 frame (11.6 ms) — s3 = 4 of 80 phones each
one frame shorter, s4 = 9 of 199 phones ±1. Mac RTF (no delegates): int8 FS2
0.011 vs fp32 0.036 (3.3x faster).

Emulator (`Medium_Phone_API_35`, arm64, profile builds, 2026-12-06). Method:
temporary `BENCH` log lines around model load and each FS2/vocoder call (not
committed), `dumpsys meminfo` PSS; in-app path driven through the UI (2–4
sentences per press, 3 presses), system path via Settings ▸ Text-to-speech ▸
Play ("Tere! Mina olen juturobot.", 2 clauses, 20 presses). RTF = compute
time / audio duration, warm calls only.

| | fp32 (64.6 MB) | int8 (16.5 MB) |
|---|---|---|
| In-app (tflite_flutter): model load | 44 ms | 24 ms |
| In-app: first FS2 call | 263 ms | 67 ms |
| In-app: FS2 RTF / vocoder RTF / total RTF | 0.119 / 0.124 / 0.244 | **0.018** / 0.132 / **0.150** |
| In-app: process PSS after load / after 3 presses | 201 / 445 MB | **165 / 352 MB** |
| System TTS (LiteRT 1.4, XNNPACK off): FS2 load (mmap) | 49–57 ms | 21–62 ms |
| System TTS: first FS2 call (2 clauses) | 921 ms | 99 ms |
| System TTS: FS2 RTF / vocoder RTF | 0.307 / 0.182 | **0.046** / 0.159 |
| System TTS: service-only PSS / native heap after plays | 282–309 / 172–196 MB | **183–189 / 123–126 MB** |

The in-app path loads the model from the asset into memory, so its RAM drops
by roughly the file-size difference. The Java service mmaps the file, yet its
native heap still drops ~60 MB (the float kernels' working buffers are larger
than the hybrid ones). The vocoder (unchanged, fp32) now dominates synthesis
time. Neither path logged an XNNPACK delegate on Android, and both
spoke with the int8 model on the emulator.

Caveat when re-measuring the system path: the engine reads its model from the
app's files dir, which `_copyModel` refreshes only when the Flutter app is
opened. Installing a different APK without opening the app keeps the old model.
