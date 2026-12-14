"""FALLBACK ONLY — flatbuffer surgery on the shipped fastspeech2 tflite.

Not used by the normal pipeline (02_export.py re-exports from the original
checkpoint, which is strictly better: deterministic, single mel_after output).
Kept for the day the checkpoints are unavailable: rewrites the two
FlexRandomUniform custom ops into the builtin RANDOM_UNIFORM (op 148,
available since TFLite ~2.9), preserving today's stochastic behavior, and
bumps min_runtime_version. Output keeps the original 5-output signature.
"""

import flatbuffers

import common

from tensorflow.lite.python import schema_py_generated as schema

RANDOM_UNIFORM = 148  # schema.BuiltinOperator.RANDOM_UNIFORM


def main():
    src = common.ORIG_FS2_TFLITE
    model = schema.ModelT.InitFromPackedBuf(memoryview(src.read_bytes()), 0)

    patched = 0
    for oc in model.operatorCodes:
        if oc.customCode and oc.customCode.decode() == "FlexRandomUniform":
            oc.customCode = None
            oc.builtinCode = RANDOM_UNIFORM
            oc.deprecatedBuiltinCode = 127  # BuiltinOperator max for the deprecated i8 field
            oc.version = 1
            patched += 1
    assert patched == 1, f"expected exactly one FlexRandomUniform opcode entry, found {patched}"

    sg = model.subgraphs[0]
    for op in sg.operators:
        oc = model.operatorCodes[op.opcodeIndex]
        if oc.builtinCode == RANDOM_UNIFORM:
            op.customOptions = None  # drop the embedded TF NodeDef
            opts = schema.RandomOptionsT()
            opts.seed, opts.seed2 = 0, 0  # nondeterministic seeds, as before
            op.builtinOptionsType = schema.BuiltinOptions.RandomOptions
            op.builtinOptions = opts

    for m in model.metadata or []:
        if m.name == b"min_runtime_version":
            buf = bytearray(model.buffers[m.buffer].data)
            new = b"2.9.0" + b"\x00" * (len(buf) - 5)
            model.buffers[m.buffer].data = list(new[: len(buf)])

    builder = flatbuffers.Builder(1024)
    builder.Finish(model.Pack(builder), b"TFL3")
    out = common.OUT_DIR / "fastspeech2-est.flexfree-surgery.tflite"
    out.write_bytes(builder.Output())
    print(f"wrote {out.name} ({out.stat().st_size/1e6:.1f} MB)")

    import tensorflow as tf
    interp = tf.lite.Interpreter(
        model_path=str(out),
        experimental_op_resolver_type=tf.lite.experimental.OpResolverType.BUILTIN_WITHOUT_DEFAULT_DELEGATES)
    outs = common.run_tflite(interp, common.fs2_inputs(common.encode("tere.")))
    print("smoke ok:", {k: v.shape for k, v in outs.items()})


if __name__ == "__main__":
    main()
