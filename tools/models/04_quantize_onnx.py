"""fp16-quantize the ONNX models for the memory-constrained Apple extensions.

out/fastspeech2-est.onnx  -> out/fastspeech2-est.fp16.onnx   (~32 MB)
out/hifigan-est.v2.onnx   -> out/hifigan-est.v2.fp16.onnx    (~2.4 MB)

keep_io_types=True so the Swift side keeps feeding/reading float32. With
--int8 additionally emits a dynamically-quantized FastSpeech2 (MatMul/Gemm
only) as the memory step-down candidate; the GAN vocoder is never int8'd
(audible degradation).
"""

import sys

import onnx
from onnx import TensorProto
from onnxconverter_common import float16

import common


def _retarget_casts(graph):
    """onnxconverter-common leaves pre-existing Cast(→FLOAT) nodes (bool/int
    masks lifted to float) untouched while converting their consumers to fp16;
    ORT then rejects the type mismatch. Point them at FLOAT16 — but never touch
    the converter's own boundary casts: keep_io_types casts ("*_cast_to_*")
    and the fp32 islands around blocked ops ("*_input_cast*"/"*_output_cast*").
    """
    fixed = 0
    for node in graph.node:
        if node.op_type == "Cast" and not any(
                tag in node.name for tag in ("_cast_to_", "_input_cast", "_output_cast")):
            for attr in node.attribute:
                if attr.name == "to" and attr.i == TensorProto.FLOAT:
                    attr.i = TensorProto.FLOAT16
                    fixed += 1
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


def main():
    to_fp16(common.OUT_DIR / "fastspeech2-est.onnx", common.OUT_DIR / "fastspeech2-est.fp16.onnx")
    to_fp16(common.OUT_DIR / "hifigan-est.v2.onnx", common.OUT_DIR / "hifigan-est.v2.fp16.onnx")

    if "--int8" in sys.argv:
        from onnxruntime.quantization import QuantType, quantize_dynamic
        dst = common.OUT_DIR / "fastspeech2-est.int8.onnx"
        quantize_dynamic(str(common.OUT_DIR / "fastspeech2-est.onnx"), str(dst),
                         weight_type=QuantType.QInt8,
                         op_types_to_quantize=["MatMul", "Gemm"])
        print(f"wrote {dst.name} ({dst.stat().st_size/1e6:.1f} MB)")


if __name__ == "__main__":
    main()
