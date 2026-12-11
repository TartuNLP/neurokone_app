"""Re-export FastSpeech2 from the original checkpoint; convert the vocoder to ONNX.

Produces, under out/:
  fastspeech2-est.tflite        flex-free float32 (builtin ops only)
  fastspeech2-est.fp16.tflite   flex-free, fp16 weights
  fastspeech2-est.int8.tflite   flex-free, dynamic-range int8 weights — SHIPPED
                                as assets/fastspeech2-est.tflite (Android + Flutter)
  (each FastSpeech2 file also as a deterministic .det twin, for 05_parity.py)
  fastspeech2-est.onnx          float32, canonical I/O names
  hifigan-est.v2.onnx           shipped 3.9MB v2 vocoder converted to ONNX
With --with-v1-vocoder additionally (NOT shipped; 14x larger than v2):
  hifigan-est.v1.tflite / .fp16.tflite / .onnx   from the provided v1 checkpoint

Why this exists: the shipped fastspeech2 tflite was exported with the fork's
`_inference()` which hardcodes training=True on f0_dropout/energy_dropout
(rate 0.5!) — making production output stochastic AND pulling in the Flex
delegate for the two RandomUniform nodes. We replace those Dropout layers with
identity before export (they hold no weights, so load_weights is unaffected),
which is the mathematically correct training=False inference.

The FS2 export exposes a SINGLE output: mel_after (post-postnet). The shipped
model exposed 5 outputs and every platform read index 0 = mel_before,
silently skipping the postnet; with one output, "read output 0" becomes
correct everywhere.

Vocoder: the provided HiFi-GAN checkpoint is a v1-architecture generator
(512 filters, ~56MB exported) — NOT the checkpoint behind the shipped 3.9MB
v2 model. The shipped v2 tflite is already flex-free and deterministic, so for
ONNX we convert it directly and keep using the v2 asset on TFLite platforms.
"""

import sys

import numpy as np
import yaml

import common

sys.path.insert(0, str(common.TFTTS_DIR))

import tensorflow as tf  # noqa: E402
import tf2onnx  # noqa: E402
import onnx  # noqa: E402
from tensorflow_tts.configs import FastSpeech2Config, HifiGANGeneratorConfig  # noqa: E402
from tensorflow_tts.models import TFFastSpeech2  # noqa: E402
from tensorflow_tts.models import fastspeech as fs_module  # noqa: E402
from tensorflow_tts.models.hifigan import TFHifiGANGenerator  # noqa: E402


def _self_attention_call(self, inputs, training=False):
    """Copy of TFFastSpeechSelfAttention.call with one change: the attention-mask
    broadcast uses expand_dims instead of `[:, tf.newaxis, tf.newaxis, :]`. The
    double-newaxis StridedSlice (new_axis_mask) has no TFLite builtin lowering in
    modern converters; expand_dims legalizes cleanly. Numerically identical.
    """
    hidden_states, attention_mask = inputs

    batch_size = tf.shape(hidden_states)[0]
    mixed_query_layer = self.query(hidden_states)
    mixed_key_layer = self.key(hidden_states)
    mixed_value_layer = self.value(hidden_states)

    query_layer = self.transpose_for_scores(mixed_query_layer, batch_size)
    key_layer = self.transpose_for_scores(mixed_key_layer, batch_size)
    value_layer = self.transpose_for_scores(mixed_value_layer, batch_size)

    attention_scores = tf.matmul(query_layer, key_layer, transpose_b=True)
    dk = tf.cast(tf.shape(key_layer)[-1], attention_scores.dtype)
    attention_scores = attention_scores / tf.math.sqrt(dk)

    if attention_mask is not None:
        extended_attention_mask = tf.expand_dims(tf.expand_dims(attention_mask, 1), 1)
        extended_attention_mask = tf.cast(extended_attention_mask, attention_scores.dtype)
        extended_attention_mask = (1.0 - extended_attention_mask) * -1e9
        attention_scores = attention_scores + extended_attention_mask

    attention_probs = tf.nn.softmax(attention_scores, axis=-1)
    attention_probs = self.dropout(attention_probs, training=training)

    context_layer = tf.matmul(attention_probs, value_layer)
    context_layer = tf.transpose(context_layer, perm=[0, 2, 1, 3])
    context_layer = tf.reshape(context_layer, (batch_size, -1, self.all_head_size))

    return (context_layer, attention_probs) if self.output_attentions else (context_layer,)


fs_module.TFFastSpeechSelfAttention.call = _self_attention_call

FS2_SIGNATURE = [
    tf.TensorSpec(shape=[1, None], dtype=tf.int32, name="input_ids"),
    tf.TensorSpec(shape=[1], dtype=tf.int32, name="speaker_ids"),
    tf.TensorSpec(shape=[1], dtype=tf.float32, name="speed_ratios"),
    tf.TensorSpec(shape=[1], dtype=tf.float32, name="f0_ratios"),
    tf.TensorSpec(shape=[1], dtype=tf.float32, name="energy_ratios"),
]
HIFIGAN_SIGNATURE = [tf.TensorSpec(shape=[1, None, 80], dtype=tf.float32, name="mel")]


def load_fastspeech2(deterministic):
    """deterministic=False keeps the fork's training=True Dropout(0.5) on the
    f0/energy embeddings — listening tests showed that noise functions as
    prosody texture (the deterministic variant sounds flatter/monotone), so
    the stochastic behavior is what ships. It no longer needs Flex: modern
    TFLite has builtin RANDOM_UNIFORM and ONNX has RandomUniformLike.
    """
    params = yaml.safe_load(common.FS2_YML.read_text())["fastspeech2_params"]
    model = TFFastSpeech2(config=FastSpeech2Config(**params), name="fastspeech2")
    if deterministic:
        model.f0_dropout = tf.keras.layers.Activation("linear", name="f0_dropout")
        model.energy_dropout = tf.keras.layers.Activation("linear", name="energy_dropout")
    model._build()
    model.load_weights(str(common.FS2_H5))
    return model


def load_hifigan():
    params = yaml.safe_load(common.HIFIGAN_YML.read_text())["hifigan_generator_params"]
    model = TFHifiGANGenerator(config=HifiGANGeneratorConfig(**params), name="hifigan_generator")
    model._build()
    model.load_weights(str(common.HIFIGAN_H5))
    return model


class Fs2Export(tf.Module):
    def __init__(self, model):
        super().__init__()
        self.model = model

    @tf.function(input_signature=FS2_SIGNATURE)
    def serving(self, input_ids, speaker_ids, speed_ratios, f0_ratios, energy_ratios):
        _, mel_after, _, _, _ = self.model._inference(
            input_ids, speaker_ids, speed_ratios, f0_ratios, energy_ratios)
        return {"mel": mel_after}


class HifiganExport(tf.Module):
    def __init__(self, model):
        super().__init__()
        self.model = model

    @tf.function(input_signature=HIFIGAN_SIGNATURE)
    def serving(self, mel):
        return {"audio": self.model.inference_tflite(mel)}


# The Android/Flutter TFLite path addresses inputs POSITIONALLY (Encoder/
# FastSpeechModel resize input 0, 1, 2… in this order), so the tflite input
# order is part of the cross-platform contract and must not drift. The TFLite
# converter does NOT preserve the signature order (it emitted energy_ratios at
# index 0, input_ids at index 4), which fed token IDs into a scalar tensor and
# crashed inference. We restore the contract order via flatbuffer surgery.
# (ONNX is fed by name, so it's unaffected.)
FS2_INPUT_CONTRACT = ["input_ids", "speaker_ids", "speed_ratios", "f0_ratios", "energy_ratios"]


def reorder_tflite_inputs(path, contract):
    import flatbuffers
    from tensorflow.lite.python import schema_py_generated as schema
    m = schema.ModelT.InitFromPackedBuf(memoryview(path.read_bytes()), 0)
    sg = m.subgraphs[0]
    by_name = {sg.tensors[ti].name.decode(): ti for ti in sg.inputs}
    assert len(sg.inputs) == len(contract), f"{path.name}: {len(sg.inputs)} inputs vs contract {contract}"
    sg.inputs = [next(t for n, t in by_name.items() if d in n) for d in contract]
    b = flatbuffers.Builder(1024)
    b.Finish(m.Pack(b), b"TFL3")
    path.write_bytes(bytes(b.Output()))


def to_tflite(concrete_fn, module, path, fp16=False, int8=False, input_contract=None):
    assert not (fp16 and int8)
    conv = tf.lite.TFLiteConverter.from_concrete_functions([concrete_fn], module)
    conv.target_spec.supported_ops = [tf.lite.OpsSet.TFLITE_BUILTINS]  # no Flex allowed
    if fp16:
        conv.optimizations = [tf.lite.Optimize.DEFAULT]
        conv.target_spec.supported_types = [tf.float16]
    if int8:
        # Dynamic-range ("hybrid") quantization: Optimize.DEFAULT WITHOUT a
        # representative dataset stores weights as int8 and quantizes
        # activations per call inside the builtin kernels. Inputs/outputs stay
        # float32, so the Dart/Java feeding code is unchanged.
        conv.optimizations = [tf.lite.Optimize.DEFAULT]
    blob = conv.convert()
    path.write_bytes(blob)
    if input_contract:
        reorder_tflite_inputs(path, input_contract)
    print(f"  wrote {path.name} ({path.stat().st_size/1e6:.1f} MB)")


def _canonicalize_and_save(proto, canonical_inputs, canonical_outputs, path):
    model = onnx.shape_inference.infer_shapes(proto)
    # Canonical, stable I/O names regardless of converter internals. Inputs are
    # matched by substring (converters emit e.g. "serving_default_input_ids:0"
    # and may reorder), outputs by position.
    rename = {}
    for want in canonical_inputs:
        matches = [v.name for v in model.graph.input if want in v.name]
        assert len(matches) == 1, f"input '{want}' not found among {[v.name for v in model.graph.input]}"
        rename[matches[0]] = want
    assert len(model.graph.output) == len(canonical_outputs), \
        f"expected {canonical_outputs}, model has {[v.name for v in model.graph.output]}"
    for i, want in enumerate(canonical_outputs):
        rename[model.graph.output[i].name] = want
    for node in model.graph.node:
        node.input[:] = [rename.get(n, n) for n in node.input]
        node.output[:] = [rename.get(n, n) for n in node.output]
    for collection in (model.graph.input, model.graph.output):
        for v in collection:
            v.name = rename.get(v.name, v.name)
    onnx.checker.check_model(model, full_check=False)
    onnx.save(model, str(path))
    print(f"  wrote {path.name} ({path.stat().st_size/1e6:.1f} MB)")


def to_onnx(concrete_fn, signature, canonical_outputs, path):
    proto, _ = tf2onnx.convert.from_function(
        tf.function(concrete_fn), input_signature=signature, opset=17)
    _canonicalize_and_save(proto, [s.name for s in signature], canonical_outputs, path)


def tflite_to_onnx(tflite_path, canonical_inputs, canonical_outputs, path):
    proto, _ = tf2onnx.convert.from_tflite(str(tflite_path), opset=17)
    _canonicalize_and_save(proto, canonical_inputs, canonical_outputs, path)


def smoke_test(tflite_path, feeds):
    # Default-on XNNPACK can't re-prepare some partitions after a
    # resize_tensor_input; plain builtin kernels handle dynamic shapes fine.
    interp = tf.lite.Interpreter(
        model_path=str(tflite_path),
        experimental_op_resolver_type=tf.lite.experimental.OpResolverType.BUILTIN_WITHOUT_DEFAULT_DELEGATES)
    outs = common.run_tflite(interp, feeds)
    name, arr = next(iter(outs.items()))
    print(f"  smoke {tflite_path.name}: {name} {arr.shape} {arr.dtype}")
    return arr


def smoke_test_onnx(onnx_path, feeds):
    import onnxruntime as ort
    sess = ort.InferenceSession(str(onnx_path), providers=["CPUExecutionProvider"])
    out = sess.run(None, feeds)[0]
    print(f"  smoke {onnx_path.name}: {sess.get_outputs()[0].name} {out.shape} {out.dtype}")
    return out


def export_fs2(deterministic):
    label = "deterministic" if deterministic else "stochastic (shipped sound)"
    suffix = ".det" if deterministic else ""
    print(f"FastSpeech2 from checkpoint, {label}:")
    fs2 = Fs2Export(load_fastspeech2(deterministic))
    fs2_fn = fs2.serving.get_concrete_function()
    to_tflite(fs2_fn, fs2, common.OUT_DIR / f"fastspeech2-est{suffix}.tflite", input_contract=FS2_INPUT_CONTRACT)
    to_tflite(fs2_fn, fs2, common.OUT_DIR / f"fastspeech2-est{suffix}.fp16.tflite", fp16=True, input_contract=FS2_INPUT_CONTRACT)
    to_tflite(fs2_fn, fs2, common.OUT_DIR / f"fastspeech2-est{suffix}.int8.tflite", int8=True, input_contract=FS2_INPUT_CONTRACT)
    to_onnx(fs2.serving, FS2_SIGNATURE, ["mel"], common.OUT_DIR / f"fastspeech2-est{suffix}.onnx")
    # The Android/Flutter path is positional — assert the contract order held.
    for variant in ("", ".fp16", ".int8"):
        path = common.OUT_DIR / f"fastspeech2-est{suffix}{variant}.tflite"
        interp = tf.lite.Interpreter(model_path=str(path))
        order = [next(c for c in FS2_INPUT_CONTRACT if c in d["name"]) for d in interp.get_input_details()]
        assert order == FS2_INPUT_CONTRACT, f"{path.name}: input order {order} != contract {FS2_INPUT_CONTRACT}"
        print(f"  {path.name} input order ✓")
    assert_hybrid_int8(common.OUT_DIR / f"fastspeech2-est{suffix}.int8.tflite")


def assert_hybrid_int8(path, max_dequantized_share=0.05):
    """The int8 FastSpeech2 must be dynamic-range ("hybrid"): float32 model
    I/O, builtin ops only, and the int8 weights consumed directly by hybrid
    kernels (CONV_2D / FULLY_CONNECTED quantize activations per call). For ops
    without a hybrid kernel the converter inserts DEQUANTIZE, which expands
    that weight back to float32 once at load — fine for the small embedding
    tables it hits today (0.5 of 16.1 MB), but if it ever spreads to the conv
    stacks the file shrinks while RAM and compute don't, so cap its share."""
    from tensorflow.lite.python import schema_py_generated as schema
    m = schema.ModelT.InitFromPackedBuf(memoryview(path.read_bytes()), 0)
    names = {v: k for k, v in vars(schema.BuiltinOperator).items() if not k.startswith("_")}

    def opname(op):
        code = m.operatorCodes[op.opcodeIndex]
        return names[max(code.builtinCode, code.deprecatedBuiltinCode)]

    ops, int8_bytes, dequantized_bytes = [], 0, 0
    for sg in m.subgraphs:   # the length regulator is a WHILE with its own subgraphs
        for op in sg.operators:
            ops.append(opname(op))
            for ti in op.inputs:
                t = sg.tensors[ti] if ti >= 0 else None
                data = m.buffers[t.buffer].data if t is not None and t.buffer else None
                if data is not None and t.type == schema.TensorType.INT8:
                    int8_bytes += len(data)
                    if ops[-1] == "DEQUANTIZE":
                        dequantized_bytes += len(data)
    main = m.subgraphs[0]
    io_types = {main.tensors[i].type for i in list(main.inputs) + list(main.outputs)}
    assert int8_bytes > 0, f"{path.name}: no int8 weights — not quantized"
    assert io_types <= {schema.TensorType.FLOAT32, schema.TensorType.INT32}, \
        f"{path.name}: model I/O must stay float32/int32, got types {io_types}"
    assert dequantized_bytes <= max_dequantized_share * int8_bytes, \
        f"{path.name}: {dequantized_bytes/1e6:.1f} of {int8_bytes/1e6:.1f} MB int8 weights are " \
        f"DEQUANTIZEd to float32 at load (cap {max_dequantized_share:.0%})"
    assert not any(o.startswith("FLEX") or o == "CUSTOM" for o in ops), f"{path.name}: non-builtin op"
    print(f"  {path.name}: hybrid int8 ✓ ({(int8_bytes - dequantized_bytes)/1e6:.1f} MB int8 weights "
          f"in hybrid kernels, {dequantized_bytes/1e6:.1f} MB dequantized at load, "
          f"{ops.count('RANDOM_UNIFORM')} RANDOM_UNIFORM)")


def assert_stochasticity(run, feeds, want_stochastic, label):
    """tf2onnx ships a dropout rewriter that can silently strip the noise; a
    deterministic 'stochastic' artifact would flatten prosody on one platform
    only. Fail loudly instead."""
    a = next(iter(run(feeds).values()))
    b = next(iter(run(feeds).values()))
    same_shape = a.shape == b.shape
    identical = same_shape and bool(np.array_equal(a, b))
    if want_stochastic and identical:
        raise SystemExit(f"{label}: expected stochastic output but runs are identical "
                         "(dropout was stripped during conversion)")
    if not want_stochastic and not identical:
        raise SystemExit(f"{label}: expected deterministic output but runs differ")
    print(f"  {label}: {'stochastic' if not identical else 'deterministic'} ✓")


def main():
    common.assert_mapper_matches()
    common.OUT_DIR.mkdir(exist_ok=True)

    export_fs2(deterministic=False)  # shipping variant
    export_fs2(deterministic=True)   # alternate, kept for comparison

    print("HiFi-GAN v2 (shipped tflite -> ONNX):")
    tflite_to_onnx(common.ORIG_HIFIGAN_TFLITE, ["mel"], ["audio"],
                   common.OUT_DIR / "hifigan-est.v2.onnx")

    if "--with-v1-vocoder" in sys.argv:
        print("HiFi-GAN v1 (from provided checkpoint; optional, large):")
        hifi = HifiganExport(load_hifigan())
        hifi_fn = hifi.serving.get_concrete_function()
        to_tflite(hifi_fn, hifi, common.OUT_DIR / "hifigan-est.v1.tflite")
        to_tflite(hifi_fn, hifi, common.OUT_DIR / "hifigan-est.v1.fp16.tflite", fp16=True)
        to_onnx(hifi.serving, HIFIGAN_SIGNATURE, ["audio"], common.OUT_DIR / "hifigan-est.v1.onnx")

    print("Smoke tests:")
    ids = common.encode(common.TEST_SENTENCES[0])
    feeds = common.fs2_inputs(ids)

    def tfl_runner(path):
        interp = tf.lite.Interpreter(
            model_path=str(path),
            experimental_op_resolver_type=tf.lite.experimental.OpResolverType.BUILTIN_WITHOUT_DEFAULT_DELEGATES)
        return lambda f: common.run_tflite(interp, f)

    def onnx_runner(path):
        import onnxruntime as ort
        sess = ort.InferenceSession(str(path), providers=["CPUExecutionProvider"])
        return lambda f: {o.name: v for o, v in zip(sess.get_outputs(), sess.run(None, f))}

    assert_stochasticity(tfl_runner(common.OUT_DIR / "fastspeech2-est.tflite"), feeds, True, "tflite stochastic")
    assert_stochasticity(onnx_runner(common.OUT_DIR / "fastspeech2-est.onnx"), feeds, True, "onnx stochastic")
    assert_stochasticity(tfl_runner(common.OUT_DIR / "fastspeech2-est.det.tflite"), feeds, False, "tflite deterministic")
    assert_stochasticity(onnx_runner(common.OUT_DIR / "fastspeech2-est.det.onnx"), feeds, False, "onnx deterministic")
    # Quantization must not touch the inference-time dropout (prosody texture).
    assert_stochasticity(tfl_runner(common.OUT_DIR / "fastspeech2-est.int8.tflite"), feeds, True, "tflite int8 stochastic")
    assert_stochasticity(tfl_runner(common.OUT_DIR / "fastspeech2-est.det.int8.tflite"), feeds, False, "tflite int8 deterministic")

    mel = smoke_test(common.OUT_DIR / "fastspeech2-est.tflite", feeds)
    audio = smoke_test_onnx(common.OUT_DIR / "hifigan-est.v2.onnx",
                            {"mel": np.asarray(mel, np.float32)})
    common.write_wav(common.OUT_DIR / "listen" / "smoke.wav", audio)


if __name__ == "__main__":
    main()
