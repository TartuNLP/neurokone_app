# Piper (VITS) pilot — future model architecture

Decision record and recipe for replacing FastSpeech2 + HiFi-GAN with a single
[piper1-gpl](https://github.com/OHF-Voice/piper1-gpl) VITS model. Compared and
adopted as a gated follow-up in the 2026-06 planning round.

## Why (comparison summary)

| Axis | FastSpeech2 + HiFi-GAN (current) | Piper/VITS |
|---|---|---|
| Model files | 2 (64.6MB + 3.9MB fp32) | 1 (~60-75MB fp32, ~22MB int8 proven) |
| Runtime | TFLite (Android) + ONNX (Apple) | ONNX everywhere — could unify Android on `onnxruntime-android` too |
| Pipeline | two passes + mel chunking/crossfade code | one pass, audio out; the whole vocoder stage in `apple/Shared/Synthesizer.swift` disappears |
| Memory profile | quadratic attention over mel length (needs the 120-char clause cap) | attention over the short text sequence only; conv decoder; sentence streaming |
| Training stack | TensorFlowTTS, unmaintained (~2021), old-TF pins | PyTorch Lightning, pip-installable, fine-tune from any-language checkpoint, multi-speaker CSV |
| RTF | untested historically | ~0.2 on Pi-4-class CPU (its design target) |

Two honest gaps, both mitigated:

1. **GPL-3.0** (embeds espeak-ng). Mitigation: GPL stays server-side. Train in
   piper's *phoneme-ID mode* with our own 44-char Estonian alphabet (the
   current model proves character input works for Estonian — the app's
   preprocessors keep doing normalization exactly as today). The shipped apps
   contain only the trained weights + our own ORT inference code; espeak-ng
   never ships on-device. Publish the training fork as a separate TartuNLP
   repo under GPL as usual.
2. **No deterministic pitch knob** (vanilla VITS exposes `length_scale` for
   speed + noise scales; the current `f0_ratios` pitch control has no direct
   equivalent). Options after the pilot: accept reduced pitch range and map
   system pitch to a cheap audio-layer shift, or add pitch conditioning to the
   training fork (more work, full parity).

## Pilot recipe

1. **Corpus.** Locate the 10-speaker corpus used for the FastSpeech2 training
   (referenced by the TensorFlowTTS fork's `est/` + `preprocess-commands.txt`;
   ask around for the dump). Convert with `prepare_corpus.py` to piper's
   layout: 22.05 kHz wavs + `metadata.csv` lines `wav|speaker|text`.
2. **Environment** (GPU machine, 8-24GB VRAM):

   ```sh
   python3 -m venv .venv && .venv/bin/pip install piper-tts[train]
   ```

3. **Fine-tune** from an official multi-speaker medium checkpoint (any
   language; per piper docs this dramatically shortens training):

   ```sh
   python3 -m piper.train fit \
     --data.voice_name neurokone \
     --data.csv_path corpus/metadata.csv \
     --data.audio_dir corpus/wav/ \
     --model.sample_rate 22050 \
     --ckpt_path /path/to/multispeaker-medium.ckpt
   ```

   For the character-input (GPL-free runtime) variant, configure piper's
   phoneme-ID mode with the 44-symbol table from `tools/models/common.py`
   instead of `--data.espeak_voice` — this is the "code adjusted for Estonian"
   piece; keep the mapping byte-identical to the app's encoders.
4. **Export + quantize:**

   ```sh
   python3 -m piper.train.export_onnx --checkpoint ckpt.ckpt --output-file neurokone-vits.onnx
   ```

   then fp16/int8 via `tools/models/04_quantize_onnx.py` (same script).
5. **Evaluate (GATE).** AB-listen against the current voices per speaker using
   the `tools/models/05_parity.py` WAV harness; measure RTF + peak RSS
   on-device with the existing ORT extension. Adopt only if quality ≥ current
   on the listening panel AND memory ≤ the current fp16 artifacts.
6. **Swap.** One `.onnx` replaces both files in `apple/Models/`;
   `Synthesizer.swift` drops the vocoder/chunking stage (inputs: ids +
   scales, output: audio); map speed → `length_scale`. Android/Flutter move to
   `onnxruntime-android`/Dart ORT, deleting the remaining TFLite paths — one
   runtime and one model file on every platform.

## Licensing hygiene checklist

- [ ] Training fork lives in a separate TartuNLP repo (GPL-3.0).
- [ ] App repo receives only the exported `.onnx` + config JSON.
- [ ] No espeak-ng / piper inference library linked into any app target.
