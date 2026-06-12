"""GATE 0: parity + listening artifacts for the re-exported models.

The shipped FastSpeech2 is stochastic (training=True dropout). Its run-to-run
NOISE FLOOR (MAE between two runs on identical input) is reported next to the
new-vs-orig delta — but the new deterministic model is the *clean* inference
path, so a systematic shift above the floor is expected and intended; whether
it sounds equal-or-better is decided by the listening WAVs, not by MAE.
Auto-gated instead: deterministic pairs (new tflite vs new onnx), fp16
deltas (with ±1 frame tolerance for duration-rounding boundaries), vocoder SNR.

Also quantifies the postnet-skip bug (shipped app read mel_BEFORE) and writes
listening WAVs under out/listen/:
  <sent>__shipped.wav    what users hear today (orig output0 mel_before + v2 vocoder)
  <sent>__new_fp32.wav   new tflite fp32 + v2 vocoder tflite     (Android path)
  <sent>__new_fp16onnx.wav  new fp16 onnx + v2 onnx vocoder      (Apple extension path)
Prints per-variant RTF (this Mac, CPU) as an early performance signal.
"""

import json
import time

import numpy as np

import common

import tensorflow as tf  # noqa: E402  (after common to keep import cost obvious)
import onnxruntime as ort  # noqa: E402

NO_DELEGATES = tf.lite.experimental.OpResolverType.BUILTIN_WITHOUT_DEFAULT_DELEGATES


def tflite_runner(path):
    interp = tf.lite.Interpreter(model_path=str(path),
                                 experimental_op_resolver_type=NO_DELEGATES)

    def run(feeds):
        return common.run_tflite(interp, feeds)
    return run


def onnx_runner(path):
    sess = ort.InferenceSession(str(path), providers=["CPUExecutionProvider"])

    def run(feeds):
        outs = sess.run(None, feeds)
        return {o.name: v for o, v in zip(sess.get_outputs(), outs)}
    return run


def mae(a, b, frame_tolerance=0):
    """MAE over mel frames, plus the frame-count delta.

    fp16 duration rounding can shift ONE phone's length by a frame; everything
    after that boundary is then offset, so frame-wise MAE becomes meaningless
    while the audio stays perceptually identical. Callers gate on MAE only
    when frame_delta == 0 and flag shifted entries for the listening check.
    """
    a, b = np.asarray(a, np.float32), np.asarray(b, np.float32)
    delta = abs(a.shape[1] - b.shape[1])
    if a.shape != b.shape:
        assert delta <= frame_tolerance, f"shape mismatch {a.shape} vs {b.shape}"
        n = min(a.shape[1], b.shape[1])
        a, b = a[:, :n], b[:, :n]
    return float(np.abs(a - b).mean()), delta


def snr_db(ref, x):
    ref, x = np.asarray(ref, np.float64).ravel(), np.asarray(x, np.float64).ravel()
    n = min(len(ref), len(x))
    ref, x = ref[:n], x[:n]
    noise = ref - x
    return float(10 * np.log10((ref ** 2).sum() / max((noise ** 2).sum(), 1e-30)))


def main():
    common.assert_mapper_matches()
    listen = common.OUT_DIR / "listen"
    listen.mkdir(parents=True, exist_ok=True)

    orig_fs2 = tflite_runner(common.ORIG_FS2_TFLITE)          # 5 outputs, stochastic
    new_fs2_32 = tflite_runner(common.OUT_DIR / "fastspeech2-est.tflite")
    new_fs2_16 = tflite_runner(common.OUT_DIR / "fastspeech2-est.fp16.tflite")
    onnx_fs2_32 = onnx_runner(common.OUT_DIR / "fastspeech2-est.onnx")
    onnx_fs2_16 = onnx_runner(common.OUT_DIR / "fastspeech2-est.fp16.onnx")
    voc_tfl = tflite_runner(common.ORIG_HIFIGAN_TFLITE)
    voc_onnx_32 = onnx_runner(common.OUT_DIR / "hifigan-est.v2.onnx")
    voc_onnx_16 = onnx_runner(common.OUT_DIR / "hifigan-est.v2.fp16.onnx")

    def orig_mels(feeds):
        outs = orig_fs2(feeds)
        return outs["Identity"], outs["Identity_1"]  # mel_before, mel_after

    report = {"sentences": [], "thresholds": {"floor_factor": 1.25, "fp16_vs_fp32_mae": 2e-2,
                                              "det_pair_mae": 1e-3, "vocoder_snr_db": 30.0}}
    rtf_acc = {}

    def timed(tag, fn, feeds):
        t0 = time.perf_counter()
        out = fn(feeds)
        rtf_acc.setdefault(tag, 0.0)
        rtf_acc[tag] += time.perf_counter() - t0
        return out

    total_audio_s = 0.0
    for si, sent in enumerate(common.TEST_SENTENCES):
        feeds = common.fs2_inputs(common.encode(sent), speaker=si % len(common.SPEAKERS))

        before_a, after_a = orig_mels(feeds)
        _, after_b = orig_mels(feeds)
        floor, _ = mae(after_a, after_b)
        postnet_delta, _ = mae(before_a, after_a)

        mel32 = timed("fs2_tflite_fp32", new_fs2_32, feeds).popitem()[1]
        mel16 = new_fs2_16(feeds).popitem()[1]
        o32 = timed("fs2_onnx_fp32", onnx_fs2_32, feeds)["mel"]
        o16 = timed("fs2_onnx_fp16", onnx_fs2_16, feeds)["mel"]

        new32_vs_orig, _ = mae(mel32, after_a)
        onnx_pair, _ = mae(o32, mel32)
        fp16tfl, fp16tfl_shift = mae(mel16, mel32, frame_tolerance=1)
        fp16onnx, fp16onnx_shift = mae(o16, mel32, frame_tolerance=1)
        entry = {
            "sentence": sent[:40], "speaker": si % len(common.SPEAKERS),
            "frames": int(after_a.shape[1]),
            "noise_floor_mae": floor,
            "postnet_skip_mae": postnet_delta,        # how wrong "output 0" was
            "new32_vs_orig_mae": new32_vs_orig,       # report-only, see docstring
            "onnx32_vs_new32_mae": onnx_pair,         # deterministic pair
            "fp16tfl_vs_new32_mae": fp16tfl,
            "fp16onnx_vs_new32_mae": fp16onnx,
            "fp16_frame_shift": max(fp16tfl_shift, fp16onnx_shift),
        }

        audio_shipped = voc_tfl({"mel": np.ascontiguousarray(before_a)}).popitem()[1]
        audio_new = timed("voc_tflite", voc_tfl, {"mel": np.ascontiguousarray(mel32)}).popitem()[1]
        audio_onnx32 = timed("voc_onnx_fp32", voc_onnx_32, {"mel": np.ascontiguousarray(mel32)})["audio"]
        audio_onnx16 = voc_onnx_16({"mel": np.ascontiguousarray(o16)})["audio"]
        entry["vocoder_onnx_vs_tflite_snr_db"] = snr_db(audio_new, audio_onnx32)

        slug = f"s{si}"
        common.write_wav(listen / f"{slug}__shipped.wav", audio_shipped)
        common.write_wav(listen / f"{slug}__new_fp32.wav", audio_new)
        common.write_wav(listen / f"{slug}__new_fp16onnx.wav", audio_onnx16)
        total_audio_s += audio_new.size / common.SAMPLE_RATE

        report["sentences"].append(entry)
        print(f"s{si} frames={entry['frames']:4d} floor={floor:.4f} "
              f"new32-vs-orig={entry['new32_vs_orig_mae']:.4f} "
              f"onnx-pair={entry['onnx32_vs_new32_mae']:.2e} "
              f"fp16onnx={entry['fp16onnx_vs_new32_mae']:.4f} "
              f"vocSNR={entry['vocoder_onnx_vs_tflite_snr_db']:.1f}dB "
              f"postnetSkip={postnet_delta:.4f}")

    # Aggregate gate (new-vs-orig is judged by listening, not thresholded)
    fails = []
    for e in report["sentences"]:
        if e["onnx32_vs_new32_mae"] > 1e-3:
            fails.append("onnx-pair mae > 1e-3")
        if e["fp16_frame_shift"] == 0 and e["fp16onnx_vs_new32_mae"] > 2e-2:
            fails.append("fp16 mae > 2e-2")
        if e["fp16_frame_shift"]:
            # One-frame duration shift: MAE is meaningless, ears decide.
            print(f"  note: '{e['sentence']}' fp16 shifted {e['fp16_frame_shift']} frame(s); "
                  f"check its listening WAV")
        if e["vocoder_onnx_vs_tflite_snr_db"] < 30:
            fails.append("vocoder snr < 30dB")

    report["rtf"] = {tag: t / total_audio_s for tag, t in rtf_acc.items()}
    report["gate"] = "PASS" if not fails else f"FAIL: {fails}"
    (common.OUT_DIR / "parity_report.json").write_text(json.dumps(report, indent=2))
    print(f"\nRTF (this Mac, CPU, lower=faster): "
          + ", ".join(f"{k}={v:.3f}" for k, v in report["rtf"].items()))
    print(f"GATE 0: {report['gate']}")
    print(f"Listening WAVs in {listen} — human sign-off required for the gate.")


if __name__ == "__main__":
    main()
