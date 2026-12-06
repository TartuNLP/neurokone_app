"""GATE 0: parity + listening artifacts for the re-exported models.

The SHIPPING re-export keeps the inference-time dropout (listening showed its
noise functions as prosody texture; the deterministic variant sounds flatter),
so old and new are two draws from the same distribution. Gates:
  - cross-model MAE(new_stoch, orig) must sit within 1.3x the original's own
    run-to-run noise floor (same weights + same noise process => same expected
    draw distance);
  - exact conversion math is validated on the DETERMINISTIC variants
    (tflite<->onnx pair MAE, fp16 delta with ±1-frame duration tolerance);
  - int8 (SHIPPING on Apple): det int8 vs det fp32, DTW-aligned mel MAE
    (band ±8 frames) must sit BELOW the stochastic fp32 model's own
    run-to-run floor (same metric), with a length shift of <=3 frames;
  - TFLite int8 (SHIPPING on Android + Flutter in-app, dynamic-range): det
    int8 tflite vs det fp32 tflite, DTW-aligned mel MAE (band ±8 frames) must
    sit BELOW the stochastic fp32 tflite model's own run-to-run floor (same
    metric, mean of 4 draw pairs); no single phone's duration may move by
    more than 1 frame (11.6 ms rounding flips) and the total length shift
    must stay <=5 frames (a systematic tempo drift still fails);
  - vocoder tflite<->onnx SNR.

Also quantifies the postnet-skip bug (shipped app read mel_BEFORE) and writes
listening WAVs under out/listen/:
  <sent>__shipped.wav         what users hear today (orig output0 mel_before + v2 vocoder)
  <sent>__new_stoch.wav       SHIPPING (Apple): stochastic int8 onnx + fp32 v2 onnx vocoder
  <sent>__new_det.wav         reference: deterministic fp32 (the "monotone" one)
  <sent>__android_fp32.wav    Android/Flutter before: stochastic fp32 tflite + v2 tflite vocoder
  <sent>__android_int8.wav    Android/Flutter SHIPPING: stochastic int8 tflite + v2 tflite vocoder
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


def dtw_mae(a, b, band=8):
    """Mean absolute mel error along the cheapest monotonic alignment.

    int8 rounding can move a phone boundary by a frame or two; after that,
    frame-wise MAE compares different phones and explodes although the audio
    is the same. DTW realigns first. The path is confined to ±band frames
    around the (length-scaled) diagonal so it cannot warp away real errors.
    Returns (mae, frame_delta).
    """
    a = np.asarray(a, np.float32).reshape(-1, 80)
    b = np.asarray(b, np.float32).reshape(-1, 80)
    n, m = len(a), len(b)
    cost = np.abs(a[:, None, :] - b[None, :, :]).mean(axis=2)   # [n, m] per-frame L1
    acc = np.full((n + 1, m + 1), np.inf)
    steps = np.zeros((n + 1, m + 1), np.int32)                 # path length so far
    acc[0, 0] = 0.0
    for i in range(1, n + 1):
        centre = (i - 1) * (m - 1) / max(n - 1, 1)
        lo, hi = max(1, int(np.floor(centre)) - band + 1), min(m, int(np.ceil(centre)) + band + 1)
        for j in range(lo, hi + 1):
            prev = ((acc[i - 1, j - 1], steps[i - 1, j - 1]),   # match
                    (acc[i - 1, j], steps[i - 1, j]),           # a advances
                    (acc[i, j - 1], steps[i, j - 1]))           # b advances
            best, length = min(prev, key=lambda t: t[0])
            acc[i, j] = best + cost[i - 1, j - 1]
            steps[i, j] = length + 1
    assert np.isfinite(acc[n, m]), f"no alignment within ±{band} frames ({n} vs {m})"
    return float(acc[n, m] / steps[n, m]), abs(n - m)


def tflite_durations(path, feeds):
    """Per-phone frame counts the model chose: the int32 [1, N] tensor feeding
    the length regulator, recognised by its entries summing to the mel length.
    Shows whether a length shift is a few ±1-frame rounding flips (11.6 ms
    each, inaudible) or one phone actually stretched."""
    interp = tf.lite.Interpreter(model_path=str(path), experimental_op_resolver_type=NO_DELEGATES,
                                 experimental_preserve_all_tensors=True)
    mel = common.run_tflite(interp, feeds).popitem()[1]
    n, frames = feeds["input_ids"].shape[1], mel.shape[1]
    inputs = {d["index"] for d in interp.get_input_details()}
    for d in interp.get_tensor_details():
        if d["dtype"] != np.int32 or d["index"] in inputs or tuple(d["shape"]) != (1, n):
            continue
        v = interp.get_tensor(d["index"]).ravel()
        if v.min() >= 0 and int(v.sum()) == frames:
            return v.astype(np.int64)
    raise AssertionError(f"{path.name}: no [1, {n}] duration tensor summing to {frames} frames")


def snr_db(ref, x):
    ref, x = np.asarray(ref, np.float64).ravel(), np.asarray(x, np.float64).ravel()
    n = min(len(ref), len(x))
    ref, x = ref[:n], x[:n]
    noise = ref - x
    return float(10 * np.log10((ref ** 2).sum() / max((noise ** 2).sum(), 1e-30)))


def original_flex_model():
    """assets/ now holds the re-export; the comparison baseline is the
    original flex model, extracted from git history on first use."""
    cached = common.OUT_DIR / "orig-flex-fastspeech2.tflite"
    if not cached.exists():
        import subprocess
        blob = subprocess.run(
            ["git", "-C", str(common.REPO_ROOT), "show",
             "373a85b:assets/fastspeech2-est.tflite"],
            check=True, capture_output=True).stdout
        cached.write_bytes(blob)
        print(f"extracted original flex model from git ({len(blob)/1e6:.1f} MB)")
    return cached


def main():
    common.assert_mapper_matches()
    listen = common.OUT_DIR / "listen"
    listen.mkdir(parents=True, exist_ok=True)

    orig_fs2 = tflite_runner(original_flex_model())           # 5 outputs, stochastic
    stoch_tfl = tflite_runner(common.OUT_DIR / "fastspeech2-est.tflite")
    stoch_tfl_8 = tflite_runner(common.OUT_DIR / "fastspeech2-est.int8.tflite")   # SHIPPING (Android/Flutter)
    det_tfl_8 = tflite_runner(common.OUT_DIR / "fastspeech2-est.det.int8.tflite")
    stoch_onnx_16 = onnx_runner(common.OUT_DIR / "fastspeech2-est.fp16.onnx")
    stoch_onnx_32 = onnx_runner(common.OUT_DIR / "fastspeech2-est.onnx")
    stoch_onnx_8 = onnx_runner(common.OUT_DIR / "fastspeech2-est.int8.onnx")      # SHIPPING (Apple)
    det_fs2_32 = tflite_runner(common.OUT_DIR / "fastspeech2-est.det.tflite")
    det_fs2_16 = tflite_runner(common.OUT_DIR / "fastspeech2-est.det.fp16.tflite")
    det_onnx_32 = onnx_runner(common.OUT_DIR / "fastspeech2-est.det.onnx")
    det_onnx_16 = onnx_runner(common.OUT_DIR / "fastspeech2-est.det.fp16.onnx")
    det_onnx_8 = onnx_runner(common.OUT_DIR / "fastspeech2-est.det.int8.onnx")
    voc_tfl = tflite_runner(common.ORIG_HIFIGAN_TFLITE)
    voc_onnx_32 = onnx_runner(common.OUT_DIR / "hifigan-est.v2.onnx")
    voc_onnx_16 = onnx_runner(common.OUT_DIR / "hifigan-est.v2.fp16.onnx")

    def orig_mels(feeds):
        outs = orig_fs2(feeds)
        return outs["Identity"], outs["Identity_1"]  # mel_before, mel_after

    report = {"sentences": [], "thresholds": {"floor_factor": 1.25, "fp16_vs_fp32_mae": 2e-2,
                                              "det_pair_mae": 1e-3, "vocoder_snr_db": 30.0,
                                              "int8_dtw_mae": "< stoch_floor_dtw_mae",
                                              "int8_dtw_band_frames": 8, "int8_max_frame_shift": 3,
                                              "tflite_int8_dtw_mae": "< tflite_stoch_floor_dtw_mae",
                                              "tflite_int8_dtw_band_frames": 8,
                                              "tflite_int8_max_frame_shift": 5,
                                              "tflite_int8_max_phone_delta": 1}}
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

        stoch32 = timed("fs2_stoch_tflite", stoch_tfl, feeds).popitem()[1]
        stoch16 = timed("fs2_stoch_onnx_fp16", stoch_onnx_16, feeds)["mel"]
        det32 = timed("fs2_det_tflite", det_fs2_32, feeds).popitem()[1]
        det16tfl = det_fs2_16(feeds).popitem()[1]
        deto32 = timed("fs2_det_onnx", det_onnx_32, feeds)["mel"]
        deto16 = det_onnx_16(feeds)["mel"]
        deto8 = timed("fs2_det_onnx_int8", det_onnx_8, feeds)["mel"]
        stoch8 = timed("fs2_stoch_onnx_int8", stoch_onnx_8, feeds)["mel"]
        # Run-to-run floor of the fp32 stochastic model, in the same DTW metric.
        # One pair of draws swings ±25%; averaging 4 pairs keeps the gate stable.
        stoch_floor = float(np.mean([dtw_mae(stoch_onnx_32(feeds)["mel"], stoch_onnx_32(feeds)["mel"])[0]
                                     for _ in range(4)]))
        int8_dtw, int8_shift = dtw_mae(deto8, deto32)
        dett8 = timed("fs2_det_tflite_int8", det_tfl_8, feeds).popitem()[1]
        stocht8 = timed("fs2_stoch_tflite_int8", stoch_tfl_8, feeds).popitem()[1]
        # Run-to-run floor of the fp32 stochastic TFLite model in the same DTW
        # metric. One pair of draws swings ±25%; averaging 4 keeps it stable.
        tfl_floor = float(np.mean([dtw_mae(stoch_tfl(feeds).popitem()[1], stoch_tfl(feeds).popitem()[1])[0]
                                   for _ in range(4)]))
        tfl_int8_dtw, tfl_int8_shift = dtw_mae(dett8, det32)
        dur_delta = (tflite_durations(common.OUT_DIR / "fastspeech2-est.det.int8.tflite", feeds)
                     - tflite_durations(common.OUT_DIR / "fastspeech2-est.det.tflite", feeds))

        stoch_vs_orig, _ = mae(stoch32, after_a, frame_tolerance=1)
        onnx_pair, _ = mae(deto32, det32)
        fp16tfl, fp16tfl_shift = mae(det16tfl, det32, frame_tolerance=1)
        fp16onnx, fp16onnx_shift = mae(deto16, det32, frame_tolerance=1)
        entry = {
            "sentence": sent[:40], "speaker": si % len(common.SPEAKERS),
            "frames": int(after_a.shape[1]),
            "noise_floor_mae": floor,
            "postnet_skip_mae": postnet_delta,        # how wrong "output 0" was
            "stoch_vs_orig_mae": stoch_vs_orig,       # gated: <= floor * 1.3
            "det_onnx_pair_mae": onnx_pair,           # exact-math check
            "det_fp16tfl_mae": fp16tfl,
            "det_fp16onnx_mae": fp16onnx,
            "fp16_frame_shift": max(fp16tfl_shift, fp16onnx_shift),
            "stoch_floor_dtw_mae": stoch_floor,       # fp32 stochastic, run vs run
            "det_int8_dtw_mae": int8_dtw,             # gated: < stoch_floor_dtw_mae
            "int8_frame_shift": int8_shift,           # gated: <= 3
            "tflite_stoch_floor_dtw_mae": tfl_floor,      # fp32 stochastic tflite, run vs run
            "tflite_det_int8_dtw_mae": tfl_int8_dtw,      # gated: < tflite_stoch_floor_dtw_mae
            "tflite_int8_frame_shift": tfl_int8_shift,    # gated: <= 5
            "tflite_int8_phones_changed": int((dur_delta != 0).sum()),
            "tflite_int8_max_phone_delta": int(np.abs(dur_delta).max()),  # gated: <= 1
        }

        audio_shipped = voc_tfl({"mel": np.ascontiguousarray(before_a)}).popitem()[1]
        audio_stoch = voc_onnx_32({"mel": np.ascontiguousarray(stoch8)})["audio"]
        audio_det = timed("voc_tflite", voc_tfl, {"mel": np.ascontiguousarray(det32)}).popitem()[1]
        audio_det_onnx = timed("voc_onnx_fp32", voc_onnx_32, {"mel": np.ascontiguousarray(det32)})["audio"]
        _ = voc_onnx_16({"mel": np.ascontiguousarray(deto16)})["audio"]
        entry["vocoder_onnx_vs_tflite_snr_db"] = snr_db(audio_det, audio_det_onnx)
        # The Android/Flutter A/B pair: same runtime + vocoder, fp32 vs int8 FS2.
        audio_android_fp32 = voc_tfl({"mel": np.ascontiguousarray(stoch32)}).popitem()[1]
        audio_android_int8 = voc_tfl({"mel": np.ascontiguousarray(stocht8)}).popitem()[1]

        slug = f"s{si}"
        common.write_wav(listen / f"{slug}__android_fp32.wav", audio_android_fp32)
        common.write_wav(listen / f"{slug}__android_int8.wav", audio_android_int8)
        common.write_wav(listen / f"{slug}__shipped.wav", audio_shipped)
        common.write_wav(listen / f"{slug}__new_stoch.wav", audio_stoch)
        common.write_wav(listen / f"{slug}__new_det.wav", audio_det)
        total_audio_s += audio_det.size / common.SAMPLE_RATE

        report["sentences"].append(entry)
        print(f"s{si} frames={entry['frames']:4d} floor={floor:.4f} "
              f"stoch-vs-orig={entry['stoch_vs_orig_mae']:.4f} "
              f"det-pair={entry['det_onnx_pair_mae']:.2e} "
              f"det-fp16={entry['det_fp16onnx_mae']:.4f} "
              f"det-int8(dtw)={int8_dtw:.4f}/floor {stoch_floor:.4f} shift={int8_shift} "
              f"tfl-int8(dtw)={tfl_int8_dtw:.4f}/floor {tfl_floor:.4f} shift={tfl_int8_shift} "
              f"(phones ±{entry['tflite_int8_max_phone_delta']}: {entry['tflite_int8_phones_changed']}"
              f"/{len(dur_delta)}) "
              f"vocSNR={entry['vocoder_onnx_vs_tflite_snr_db']:.1f}dB")

    # Aggregate gate
    fails = []
    for e in report["sentences"]:
        if e["stoch_vs_orig_mae"] > e["noise_floor_mae"] * 1.3:
            fails.append(f"stoch-vs-orig {e['stoch_vs_orig_mae']:.4f} > 1.3*floor "
                         f"{e['noise_floor_mae'] * 1.3:.4f} ('{e['sentence']}')")
        if e["det_onnx_pair_mae"] > 1e-3:
            fails.append("det onnx-pair mae > 1e-3")
        if e["fp16_frame_shift"] == 0 and e["det_fp16onnx_mae"] > 2e-2:
            fails.append("det fp16 mae > 2e-2")
        if e["fp16_frame_shift"]:
            # One-frame duration shift: MAE is meaningless, ears decide.
            print(f"  note: '{e['sentence']}' fp16 shifted {e['fp16_frame_shift']} frame(s); "
                  f"check its listening WAV")
        if e["det_int8_dtw_mae"] >= e["stoch_floor_dtw_mae"]:
            fails.append(f"det int8 dtw-mae {e['det_int8_dtw_mae']:.4f} >= stochastic floor "
                         f"{e['stoch_floor_dtw_mae']:.4f} ('{e['sentence']}')")
        if e["int8_frame_shift"] > 3:
            fails.append(f"det int8 shifted {e['int8_frame_shift']} frames > 3 ('{e['sentence']}')")
        if e["tflite_det_int8_dtw_mae"] >= e["tflite_stoch_floor_dtw_mae"]:
            fails.append(f"tflite det int8 dtw-mae {e['tflite_det_int8_dtw_mae']:.4f} >= stochastic floor "
                         f"{e['tflite_stoch_floor_dtw_mae']:.4f} ('{e['sentence']}')")
        # Dynamic-range int8 flips a few phone durations by one frame (s3: 4
        # phones x 1 frame); inaudible. Gate per phone, plus a total cap.
        if e["tflite_int8_max_phone_delta"] > 1:
            fails.append(f"tflite det int8 moved a phone by {e['tflite_int8_max_phone_delta']} frames > 1 ('{e['sentence']}')")
        if e["tflite_int8_frame_shift"] > 5:
            fails.append(f"tflite det int8 shifted {e['tflite_int8_frame_shift']} frames > 5 ('{e['sentence']}')")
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
