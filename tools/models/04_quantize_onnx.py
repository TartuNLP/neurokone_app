"""Shrink the ONNX models for the memory-constrained Apple extensions.

SHIPPING (apple/Models/), since 2026-12:
out/fastspeech2-est.onnx      -> out/fastspeech2-est.int8.onnx       (~18 MB)
out/fastspeech2-est.det.onnx  -> out/fastspeech2-est.det.int8.onnx   (parity twin)
plus the fp32 vocoder out/hifigan-est.v2.onnx (4.8 MB) as-is.

int8 = dynamic quantization (int8 weights, activations quantized at run time),
per-channel, MatMul+Conv only. The GAN vocoder is never int8'd (audible
degradation risk; it is small anyway). 05_parity.py gates int8 against fp32.

Also still written (not shipped; kept as references for the parity gates):
out/*.fp16.onnx — fp16 weights with keep_io_types=True. Measured 2026-12:
fp16 saves NO resident memory, because ONNX Runtime's CPU EP upcasts fp16
weights to fp32 at load (and loads ~2x slower), so the extensions moved to
int8 + fp32 vocoder.
"""

import numpy as np
import onnx
from onnx import TensorProto
from onnxconverter_common import float16

import common


def _retarget_casts(graph):
    """onnxconverter-common converts consumers to fp16 but leaves some
    type-carrying attributes at FLOAT, which ORT rejects:
      - pre-existing Cast(→FLOAT) nodes (bool/int masks lifted to float),
      - ConstantOfShape's `value` tensor (feeds RandomUniformLike in the
        stochastic dropout subgraph),
      - explicit FLOAT `dtype` attrs on Random* nodes.
    Retarget them to FLOAT16 — but never touch the converter's own boundary
    casts: keep_io_types casts ("*_cast_to_*") and the fp32 islands around
    blocked ops ("*_input_cast*"/"*_output_cast*").
    """
    fixed = 0
    for node in graph.node:
        boundary = any(tag in node.name for tag in ("_cast_to_", "_input_cast", "_output_cast"))
        if node.op_type == "Cast" and not boundary:
            for attr in node.attribute:
                if attr.name == "to" and attr.i == TensorProto.FLOAT:
                    attr.i = TensorProto.FLOAT16
                    fixed += 1
        elif node.op_type == "ConstantOfShape" and not boundary:
            value_attr = next((a for a in node.attribute if a.name == "value"), None)
            if value_attr is None:
                # No attribute means float32 zeros per spec — conflicts with the
                # fp16 output type the converter declared. Make it explicit fp16.
                node.attribute.append(onnx.helper.make_attribute(
                    "value", onnx.numpy_helper.from_array(np.zeros(1, dtype="float16"))))
                fixed += 1
            elif value_attr.t.data_type == TensorProto.FLOAT:
                values = onnx.numpy_helper.to_array(value_attr.t)
                value_attr.t.CopyFrom(onnx.numpy_helper.from_array(
                    values.astype("float16"), value_attr.t.name))
                fixed += 1
        # Random* ops are in the converter's block list on purpose (fp32
        # islands with boundary casts) — leave their dtype attributes alone.
        for attr in node.attribute:  # recurse into Loop/If/Scan bodies
            if attr.type == onnx.AttributeProto.GRAPH:
                fixed += _retarget_casts(attr.g)
            elif attr.type == onnx.AttributeProto.GRAPHS:
                for g in attr.graphs:
                    fixed += _retarget_casts(g)
    return fixed


def to_fp16(src, dst):
    model = onnx.load(str(src))
    # Stale fp32 value_info (from shape inference at export) confuses the
    # converter's own inference pass; drop it.
    del model.graph.value_info[:]
    fp16 = float16.convert_float_to_float16(model, keep_io_types=True)
    fixed = _retarget_casts(fp16.graph)
    onnx.save(fp16, str(dst))
    print(f"wrote {dst.name} ({dst.stat().st_size/1e6:.1f} MB, retargeted {fixed} casts)")


def to_int8(src, dst):
    """Dynamic int8: weights stored int8 (per output channel), activations
    quantized per call (DynamicQuantizeLinear -> MatMulInteger/ConvInteger).
    Needs sympy (onnxruntime.quantization imports it)."""
    from onnxruntime.quantization import QuantType, quantize_dynamic
    quantize_dynamic(str(src), str(dst),
                     op_types_to_quantize=["MatMul", "Conv"],
                     weight_type=QuantType.QInt8,
                     per_channel=True)
    print(f"wrote {dst.name} ({dst.stat().st_size/1e6:.1f} MB)")


def assert_stochasticity(path, want_stochastic):
    """Quantization must not touch the inference-time dropout: the shipping
    model's RandomUniformLike noise is its prosody texture (see README)."""
    import onnxruntime as ort
    sess = ort.InferenceSession(str(path), providers=["CPUExecutionProvider"])
    feeds = common.fs2_inputs(common.encode(common.TEST_SENTENCES[1]))
    a, b = (sess.run(["mel"], feeds)[0] for _ in range(2))
    identical = a.shape == b.shape and bool(np.array_equal(a, b))
    if identical == want_stochastic:
        raise SystemExit(f"{path.name}: expected {'stochastic' if want_stochastic else 'deterministic'} "
                         f"output, got {'identical' if identical else 'differing'} runs")
    print(f"  {path.name}: {'stochastic' if want_stochastic else 'deterministic'} ✓")


def main():
    out = common.OUT_DIR
    to_fp16(out / "fastspeech2-est.onnx", out / "fastspeech2-est.fp16.onnx")
    to_fp16(out / "fastspeech2-est.det.onnx", out / "fastspeech2-est.det.fp16.onnx")
    to_fp16(out / "hifigan-est.v2.onnx", out / "hifigan-est.v2.fp16.onnx")

    to_int8(out / "fastspeech2-est.onnx", out / "fastspeech2-est.int8.onnx")      # shipping
    to_int8(out / "fastspeech2-est.det.onnx", out / "fastspeech2-est.det.int8.onnx")
    assert_stochasticity(out / "fastspeech2-est.int8.onnx", True)
    assert_stochasticity(out / "fastspeech2-est.det.int8.onnx", False)


if __name__ == "__main__":
    main()
