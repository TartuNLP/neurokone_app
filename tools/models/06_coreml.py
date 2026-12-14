"""Core ML models for the Apple speech extensions (replaces ONNX Runtime there).

Produces, under out/coreml/:
  fastspeech2-est.encoder.mlpackage   SHIPPED (apple/Models/): text -> per-phone
                                      hidden states + durations (int8 weights)
  fastspeech2-est.decoder.mlpackage   SHIPPED: length-regulated hidden -> mel
                                      (int8 weights)
  hifigan-est.v2.mlpackage            SHIPPED: mel[1,160,80] -> audio[1,40960]
                                      (fp32, static shape)
  *.fp32.mlpackage / *.fp16.mlpackage references for 05_parity.py (not shipped)

FastSpeech2 is split in two because its length regulator (repeat each phone's
hidden state `duration` times) has a data-dependent output length, which Core
ML cannot express. The Swift side (apple/Shared/FastSpeechModel.swift) does
that repeat between the two models, exactly as the original graph does:

  encoder: input_ids[1,N] i32, speaker_ids[1] i32, f0_ratios[1] f32,
           energy_ratios[1] f32, f0_dropout_mask[1,N,256] f32,
           energy_dropout_mask[1,N,256] f32
        -> hidden[1,N,256] f32, durations[1,N] f32
  (Swift) frames_i = round_half_even(durations_i * speed_ratio),
          speed_ratio = 1/sqrt(speed); hidden_i repeated frames_i times
  decoder: hidden[1,T,256] f32, speaker_ids[1] i32 -> mel[1,T,80] f32

The original model keeps Dropout(0.5) switched ON at inference on the f0 and
energy embeddings, and that noise IS the prosody texture (the deterministic
model sounds monotone). Core ML has no usable random op for this, so the
noise is an input: each mask element is 0 or 2 with probability 1/2 (TF's
dropout keeps with p=0.5 and scales kept values by 1/(1-0.5)). Swift draws a
fresh mask per call; all-ones masks give the deterministic twin. `main`
asserts the conversion is exact for a given mask and that the masks change
the output.

The vocoder is the shipped v2 HiFi-GAN (no checkpoint exists for it): the
TensorFlowTTS generator is rebuilt from its config and the weights are read
out of assets/hifigan-est.v2.tflite (asserted to reproduce that tflite to
1e-4). It is then written directly in Core ML's MIL rather than through the
TF frontend, which lowers each dilated conv into space-to-batch
reshapes/transposes that Core ML's CPU backend computes WRONG in fp32
(SNR -7 dB vs the tflite; GPU was right). Native dilated convs are exact
(SNR > 80 dB) and 8x faster.

Precision (measured on an M-series Mac; 05_parity.py gates them):
  - FastSpeech2: int8 per-channel weights for conv/linear/matmul (embedding
    tables stay fp32), fp32 compute, CPU only. 20 MB, DTW mel error >4x below
    the stochastic floor (the ONNX int8 build was ~1.4x below). fp16 compute
    is about as accurate on CPU, but in one run with GPU/ANE allowed it moved
    a test sentence by 14 frames; the encoder/decoder take flexible shapes,
    which the Neural Engine can't run anyway, and the GPU recompiles for
    every new length.
  - HiFi-GAN: fp32, CPU only, static 160 frames (the Swift side's vocoder
    chunk; the last chunk is aligned to the end of the mel, and only clips
    shorter than one chunk are padded). fp16 is NOT inaudible here: its
    activations reach ~400, so fp16 rounding costs ~31 dB median / 4 dB worst
    SNR on CPU, and the Neural Engine's output is unusable (~2 dB). fp32 on
    CPU runs at RTF ~0.005, faster than ONNX Runtime (~0.016), so nothing is
    gained by the Neural Engine.

Needs coremltools (requirements.txt); runs on macOS (prediction checks).
"""

import shutil
import sys

import numpy as np
import yaml

import common

sys.path.insert(0, str(common.TFTTS_DIR))

import tensorflow as tf  # noqa: E402
import coremltools as ct  # noqa: E402
import coremltools.optimize.coreml as cto  # noqa: E402
from coremltools.converters.mil import Builder as mb  # noqa: E402
from tensorflow.lite.python import schema_py_generated as schema  # noqa: E402
from tensorflow_tts.configs import HifiGANGeneratorConfig  # noqa: E402
from tensorflow_tts.models.hifigan import TFHifiGANGenerator, TFMultiHifiResBlock  # noqa: E402
from tensorflow_tts.models.melgan import TFConvTranspose1d  # noqa: E402

import importlib  # noqa: E402

export = importlib.import_module("02_export")   # patched self-attention + checkpoint loader

COREML_DIR = common.OUT_DIR / "coreml"
TARGET = ct.target.iOS16             # the iOS extension's deployment target (macOS 14 is newer)
MAX_POSITIONS = common.MAX_POSITIONS
VOCODER_FRAMES = common.VOCODER_CHUNK   # static input => one fixed execution plan
HOP = common.HOP_SIZE
CPU = ct.ComputeUnit.CPU_ONLY

H = common.FS2_HIDDEN
_PARAMS = yaml.safe_load(common.FS2_YML.read_text())["fastspeech2_params"]
assert _PARAMS["encoder_hidden_size"] == H and _PARAMS["decoder_hidden_size"] == H
assert _PARAMS["max_position_embeddings"] == MAX_POSITIONS

# ---------------------------------------------------------------- FastSpeech2


class Fs2Split(tf.Module):
    """The deterministic Keras FastSpeech2 (Dropout layers replaced by
    identity, see 02_export.load_fastspeech2) cut at the length regulator.
    Every op is the fork's `_inference`, in the same order; the dropout is
    re-applied as an explicit multiply by the mask inputs."""

    def __init__(self):
        super().__init__()
        self.model = export.load_fastspeech2(deterministic=True)

    @tf.function(input_signature=[
        tf.TensorSpec([1, None], tf.int32, name="input_ids"),
        tf.TensorSpec([1], tf.int32, name="speaker_ids"),
        tf.TensorSpec([1], tf.float32, name="f0_ratios"),
        tf.TensorSpec([1], tf.float32, name="energy_ratios"),
        tf.TensorSpec([1, None, H], tf.float32, name="f0_dropout_mask"),
        tf.TensorSpec([1, None, H], tf.float32, name="energy_dropout_mask")])
    def encoder(self, input_ids, speaker_ids, f0_ratios, energy_ratios, f0_dropout_mask, energy_dropout_mask):
        m = self.model
        attention_mask = tf.math.not_equal(input_ids, 0)
        embedding_output = m.embeddings([input_ids, speaker_ids], training=False)
        hidden = m.encoder([embedding_output, attention_mask], training=False)[0]
        durations = m.duration_predictor([hidden, speaker_ids, attention_mask])
        durations = tf.nn.relu(tf.math.exp(durations) - 1.0)   # speed + rounding happen in Swift
        f0 = m.f0_predictor([hidden, speaker_ids, attention_mask], training=False) * tf.expand_dims(f0_ratios, 1)
        energy = m.energy_predictor([hidden, speaker_ids, attention_mask], training=False) * tf.expand_dims(energy_ratios, 1)
        f0_embedding = m.f0_embeddings(tf.expand_dims(f0, 2)) * f0_dropout_mask
        energy_embedding = m.energy_embeddings(tf.expand_dims(energy, 2)) * energy_dropout_mask
        hidden = hidden + (f0_embedding + energy_embedding)
        return hidden, durations

    @tf.function(input_signature=[
        tf.TensorSpec([1, None, H], tf.float32, name="hidden"),
        tf.TensorSpec([1], tf.int32, name="speaker_ids")])
    def decoder(self, hidden, speaker_ids):
        m = self.model
        frames = tf.shape(hidden)[1]
        masks = tf.ones([1, frames], tf.int32)       # batch of one: every frame is real
        positions = tf.expand_dims(tf.range(1, frames + 1, dtype=tf.int32), 0)
        decoded = m.decoder([hidden, speaker_ids, masks, positions], training=False)[0]
        mel_before = m.mel_dense(decoded)
        mel = m.postnet([mel_before, masks], training=False) + mel_before
        return mel


def tf_fs2(split, ids, speaker, masks, speed=1.0):
    hidden, durations = split.encoder(*[tf.constant(v) for v in common.encoder_feeds(ids, speaker, masks).values()])
    regulated, frames = common.length_regulate(hidden.numpy(), durations.numpy(), speed)
    return split.decoder(tf.constant(regulated), tf.constant([speaker], tf.int32)).numpy(), frames


def convert_fs2(split, precision=ct.precision.FLOAT32):
    n = ct.RangeDim(1, MAX_POSITIONS, 64, symbol="N")
    t = ct.RangeDim(1, MAX_POSITIONS, 256, symbol="T")
    encoder = ct.convert(
        [split.encoder.get_concrete_function()], source="tensorflow", convert_to="mlprogram",
        inputs=[ct.TensorType("input_ids", shape=(1, n), dtype=np.int32),
                ct.TensorType("speaker_ids", shape=(1,), dtype=np.int32),
                ct.TensorType("f0_ratios", shape=(1,), dtype=np.float32),
                ct.TensorType("energy_ratios", shape=(1,), dtype=np.float32),
                ct.TensorType("f0_dropout_mask", shape=(1, n, H), dtype=np.float32),
                ct.TensorType("energy_dropout_mask", shape=(1, n, H), dtype=np.float32)],
        compute_precision=precision, minimum_deployment_target=TARGET, compute_units=CPU)
    decoder = ct.convert(
        [split.decoder.get_concrete_function()], source="tensorflow", convert_to="mlprogram",
        inputs=[ct.TensorType("hidden", shape=(1, t, H), dtype=np.float32),
                ct.TensorType("speaker_ids", shape=(1,), dtype=np.int32)],
        compute_precision=precision, minimum_deployment_target=TARGET, compute_units=CPU)
    # A concrete function's outputs come out as Identity, Identity_1, ...
    return (rename_outputs(encoder, ["hidden", "durations"]), rename_outputs(decoder, ["mel"]))


def rename_outputs(model, names):
    spec = model.get_spec()
    old = [o.name for o in spec.description.output]
    assert len(old) == len(names), f"outputs {old} vs {names}"
    for a, b in zip(old, names):
        ct.utils.rename_feature(spec, a, b)
    return ct.models.MLModel(spec, weights_dir=model.weights_dir, compute_units=CPU)


def int8_weights(model):
    """Weight-only int8 (per output channel, symmetric) on the conv / linear /
    matmul weights; compute stays fp32. The embedding gathers keep fp32
    tables (they are small, and the positional table's all-zero pad row has
    no valid per-row scale)."""
    q = cto.OpLinearQuantizerConfig(mode="linear_symmetric", dtype="int8",
                                    granularity="per_channel", weight_threshold=2048)
    return cto.linear_quantize_weights(
        model, config=cto.OptimizationConfig(op_type_configs={"conv": q, "linear": q, "matmul": q}))


# ------------------------------------------------------------------- HiFi-GAN

HIFIGAN_V2 = dict(out_channels=1, kernel_size=7, filters=128, use_bias=True,
                  upsample_scales=[8, 8, 2, 2], stacks=3, stack_kernel_size=[3, 7, 11],
                  stack_dilation_rate=[[1, 3, 5]] * 3, use_final_nolinear_activation=True,
                  is_weight_norm=False)   # TensorFlowTTS examples/hifigan/conf/hifigan.v2.yaml


def _tflite_conv_weights(path):
    """(kind, keras_kernel, bias) for every CONV_2D / TRANSPOSE_CONV, in
    execution order. The converter fused a zero bias into each conv and left
    the real one in an ADD after SQUEEZE (after BATCH_TO_SPACE_ND for the
    dilated convs), so both are summed."""
    m = schema.ModelT.InitFromPackedBuf(memoryview(path.read_bytes()), 0)
    names = {v: k for k, v in vars(schema.BuiltinOperator).items() if not k.startswith("_")}
    sg = m.subgraphs[0]

    def opname(op):
        code = m.operatorCodes[op.opcodeIndex]
        return names[max(code.builtinCode, code.deprecatedBuiltinCode)]

    def const(ti):
        if ti < 0:
            return None
        t = sg.tensors[ti]
        data = m.buffers[t.buffer].data
        if data is None or len(data) == 0:
            return None
        assert t.type == schema.TensorType.FLOAT32, f"{t.name}: not float32"
        return np.frombuffer(bytes(data), np.float32).reshape(t.shape)

    def following_bias(i, op):
        out = op.outputs[0]
        for nxt in sg.operators[i + 1:]:
            if out not in list(nxt.inputs):
                continue
            if opname(nxt) == "ADD":
                consts = [c for c in (const(x) for x in nxt.inputs) if c is not None]
                return consts[0].reshape(-1) if consts else None
            if opname(nxt) not in ("SQUEEZE", "BATCH_TO_SPACE_ND", "RESHAPE"):
                return None
            out = nxt.outputs[0]
        return None

    weights = []
    for i, op in enumerate(sg.operators):
        kind = opname(op)
        if kind not in ("CONV_2D", "TRANSPOSE_CONV"):
            continue
        f = const(op.inputs[1])
        fused = const(op.inputs[2] if kind == "CONV_2D" else (op.inputs[3] if len(op.inputs) > 3 else -1))
        bias = np.zeros(f.shape[0], np.float32) if fused is None else fused.reshape(-1)
        extra = following_bias(i, op)
        if extra is not None:
            bias = bias + extra
        if kind == "CONV_2D":
            weights.append(("conv", f[:, 0].transpose(1, 2, 0), bias))      # [out,1,k,in] -> [k,in,out]
        else:
            weights.append(("deconv", f.transpose(1, 2, 0, 3), bias))       # [out,kh,kw,in] -> [kh,kw,out,in]
    return weights


def _keras_conv_layers(model):
    """Conv layers of the generator in execution order (matches the tflite)."""
    order = []
    for layer in model.hifigan.layers:
        if isinstance(layer, tf.keras.layers.Conv1D):
            order.append(("conv", layer))
        elif isinstance(layer, TFConvTranspose1d):
            order.append(("deconv", layer.conv1d_transpose))
        elif isinstance(layer, TFMultiHifiResBlock):
            for resblock in layer.list_resblock:
                for c1, c2 in zip(resblock.blocks_1, resblock.blocks_2):
                    order.append(("conv", c1[1]))
                    order.append(("conv", c2[1]))
    return order


def load_hifigan_v2():
    """The v2 generator with the shipped tflite's weights; asserted equal to it."""
    model = TFHifiGANGenerator(HifiGANGeneratorConfig(**HIFIGAN_V2), name="hifigan_generator")
    model._build()
    src, dst = _tflite_conv_weights(common.ORIG_HIFIGAN_TFLITE), _keras_conv_layers(model)
    assert len(src) == len(dst), f"tflite has {len(src)} convs, the v2 generator {len(dst)}"
    for (kind_src, kernel, bias), (kind_dst, layer) in zip(src, dst):
        assert kind_src == kind_dst and tuple(layer.kernel.shape) == kernel.shape, \
            f"{layer.name}: {kind_dst} {tuple(layer.kernel.shape)} vs tflite {kind_src} {kernel.shape}"
        layer.kernel.assign(kernel)
        layer.bias.assign(bias)
    interp = tf.lite.Interpreter(
        model_path=str(common.ORIG_HIFIGAN_TFLITE),
        experimental_op_resolver_type=tf.lite.experimental.OpResolverType.BUILTIN_WITHOUT_DEFAULT_DELEGATES)
    rng = np.random.default_rng(0)
    for frames in (37, VOCODER_FRAMES, 500):
        mel = rng.normal(-1, 1.5, size=(1, frames, 80)).astype(np.float32)
        want = common.run_tflite(interp, {"mel": mel}).popitem()[1]
        got = model.inference_tflite(tf.constant(mel)).numpy()
        err = float(np.abs(want - got).max())
        assert want.shape == got.shape and err < 1e-4, f"rebuilt v2 vocoder != tflite ({frames} frames: {err})"
    print(f"  HiFi-GAN v2 rebuilt from {common.ORIG_HIFIGAN_TFLITE.name}: {len(src)} conv layers, "
          f"matches the tflite (max abs < 1e-4)")
    return model


def hifigan_mil(model, precision):
    """The generator as a MIL program with a static [1, 160, 80] input."""
    cfg = HifiGANGeneratorConfig(**HIFIGAN_V2)
    alpha = float(cfg.nonlinear_activation_params["alpha"])
    layers = model.hifigan.layers
    convs = [layer for layer in layers if isinstance(layer, tf.keras.layers.Conv1D)]

    def conv_weights(layer):            # Keras Conv1D [k, in, out] -> MIL [out, in, k]
        return layer.kernel.numpy().transpose(2, 1, 0).astype(np.float32), layer.bias.numpy().astype(np.float32)

    def reflect_conv(x, layer, pad, dilation=1):
        w, b = conv_weights(layer)
        x = mb.pad(x=x, pad=[pad, pad], mode="reflect")
        return mb.conv(x=x, weight=w, bias=b, dilations=[dilation], pad_type="valid")

    @mb.program(input_specs=[mb.TensorSpec(shape=(1, VOCODER_FRAMES, 80))], opset_version=TARGET)
    def prog(mel):
        x = mb.transpose(x=mel, perm=[0, 2, 1])                              # [1, 80, T]
        x = reflect_conv(x, convs[0], (cfg.kernel_size - 1) // 2)
        stage, length = 0, VOCODER_FRAMES
        for layer in layers:
            if isinstance(layer, TFConvTranspose1d):
                scale = cfg.upsample_scales[stage]
                length *= scale
                deconv = layer.conv1d_transpose
                weight = deconv.kernel.numpy()[:, 0].transpose(2, 1, 0).astype(np.float32)   # [in, out, k]
                x = mb.leaky_relu(x=x, alpha=alpha)
                # Keras "same" for a stride-s, kernel-2s transposed conv crops s/2 per side.
                x = mb.conv_transpose(x=x, weight=weight, bias=deconv.bias.numpy().astype(np.float32),
                                      strides=[scale], pad_type="custom", pad=[scale // 2, scale - scale // 2],
                                      output_shape=[1, weight.shape[1], length])
            elif isinstance(layer, TFMultiHifiResBlock):
                total = None
                for resblock in layer.list_resblock:
                    y = x
                    for (pad1, conv1), (pad2, conv2) in zip(resblock.blocks_1, resblock.blocks_2):
                        xt = mb.leaky_relu(x=y, alpha=alpha)
                        xt = reflect_conv(xt, conv1, pad1.padding_size, int(conv1.dilation_rate[0]))
                        xt = mb.leaky_relu(x=xt, alpha=alpha)
                        xt = reflect_conv(xt, conv2, pad2.padding_size)
                        y = mb.add(x=xt, y=y)
                    total = y if total is None else mb.add(x=total, y=y)
                x = mb.real_div(x=total, y=np.float32(len(layer.list_resblock)))
                stage += 1
        x = mb.leaky_relu(x=x, alpha=alpha)
        x = reflect_conv(x, convs[-1], (cfg.kernel_size - 1) // 2)
        x = mb.tanh(x=x)
        return mb.reshape(x=x, shape=[1, VOCODER_FRAMES * HOP], name="audio")

    return ct.convert(prog, convert_to="mlprogram", compute_precision=precision,
                      minimum_deployment_target=TARGET, compute_units=CPU)


# ------------------------------------------------------------------ packaging


def describe(model, short, inputs, outputs, precision):
    model.author = "TartuNLP (converted by tools/models/06_coreml.py)"
    model.license = "See the neurokone_app repository"
    model.short_description = short
    model.version = "1"
    meta = model.user_defined_metadata
    meta["precision"] = precision
    meta["coremltools"] = ct.__version__
    meta["speakers"] = ",".join(common.SPEAKERS)
    for name, text in inputs.items():
        model.input_description[name] = text
    for name, text in outputs.items():
        model.output_description[name] = text
    return model


def save(model, name, sample):
    """Save, canonicalize, and check that the package on disk predicts exactly
    what the in-memory model does on `sample`."""
    path = COREML_DIR / f"{name}.mlpackage"
    if path.exists():
        shutil.rmtree(path)
    model.save(str(path))
    _stable_package(path)
    want, got = model.predict(sample), ct.models.MLModel(str(path), compute_units=CPU).predict(sample)
    for key in want:
        assert np.array_equal(want[key], got[key]), f"{path.name}: saved package predicts differently ({key})"
    size = sum(f.stat().st_size for f in path.rglob("*") if f.is_file())
    print(f"  wrote {path.name} ({size / 1e6:.1f} MB)")
    return path


def _stable_package(path):
    """Make a saved .mlpackage byte-reproducible, so that rerunning the
    converter leaves apple/Models/ unchanged when the models are.

    - Manifest.json keys its items by random UUIDs: derive them from the path.
    - The TF frontend's topological sort breaks ties by object identity, so a
      few independent const ops (and their weight blobs) swap places between
      runs. Sort each run of consecutive const ops by name (they have no
      inputs and every consumer comes after the run, so this is always
      valid), then rewrite weight.bin in op order.
    """
    import json
    import uuid
    from coremltools.libmilstoragepython import _BlobStorageReader, _BlobStorageWriter
    from coremltools.proto import MIL_pb2, Model_pb2

    data_dir = path / "Data" / "com.apple.CoreML"
    spec = Model_pb2.Model()
    spec.ParseFromString((data_dir / "model.mlmodel").read_bytes())
    blobs = []                       # blobFileValue messages, in the new op order
    for function in spec.mlProgram.functions.values():
        for block in function.block_specializations.values():
            ordered, run = [], []
            for op in block.operations:
                copy = MIL_pb2.Operation()
                copy.CopyFrom(op)
                if op.type == "const":
                    run.append(copy)
                    continue
                ordered += sorted(run, key=lambda o: o.outputs[0].name) + [copy]
                run = []
            ordered += sorted(run, key=lambda o: o.outputs[0].name)
            del block.operations[:]
            block.operations.extend(ordered)
            for op in block.operations:
                assert not op.blocks, "nested blocks are not canonicalized"
                for name in sorted(op.attributes):
                    value = op.attributes[name]
                    if value.HasField("blobFileValue"):
                        blobs.append((value.type.tensorType.dataType, value.blobFileValue))
    weights = data_dir / "weights" / "weight.bin"
    if blobs:
        kinds = {MIL_pb2.FLOAT32: "float", MIL_pb2.FLOAT16: "fp16", MIL_pb2.INT8: "int8",
                 MIL_pb2.UINT8: "uint8", MIL_pb2.INT32: "int32"}
        reader = _BlobStorageReader(str(weights))
        payloads = [(dtype, blob, getattr(reader, f"read_{kinds[dtype]}_data")(blob.offset))
                    for dtype, blob in blobs]
        del reader
        rewritten = weights.with_suffix(".tmp")
        writer = _BlobStorageWriter(str(rewritten), truncate_file=True)
        for dtype, blob, payload in payloads:
            blob.offset = getattr(writer, f"write_{kinds[dtype]}_data")(payload)
        del writer
        rewritten.replace(weights)
    (data_dir / "model.mlmodel").write_bytes(spec.SerializeToString(deterministic=True))

    manifest = path / "Manifest.json"
    data = json.loads(manifest.read_text())
    rename = {old: str(uuid.uuid5(uuid.NAMESPACE_URL, f"neurokone/{entry['path']}")).upper()
              for old, entry in data["itemInfoEntries"].items()}
    data["itemInfoEntries"] = {rename[k]: v for k, v in data["itemInfoEntries"].items()}
    data["rootModelIdentifier"] = rename[data["rootModelIdentifier"]]
    manifest.write_text(json.dumps(data, indent=4, sort_keys=True) + "\n")


ENCODER_DOC = {
    "input_ids": "Symbol IDs (44-symbol table; 0 = pad, masked out)",
    "speaker_ids": "Voice index 0-9 (Mari ... Peeter)",
    "f0_ratios": "Pitch multiplier",
    "energy_ratios": "Energy multiplier",
    "f0_dropout_mask": "Inference-time dropout on the f0 embedding: each element 0 or 2 with p=1/2 (all 1 = deterministic)",
    "energy_dropout_mask": "Same for the energy embedding",
}
ENCODER_OUT_DOC = {
    "hidden": "Per-symbol hidden states incl. f0/energy embeddings",
    "durations": "Per-symbol frame counts before speed scaling and rounding",
}


def main():
    common.assert_mapper_matches()
    COREML_DIR.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(1234)

    print("FastSpeech2 (checkpoint -> encoder/decoder split):")
    split = Fs2Split()
    reference = export.load_fastspeech2(deterministic=True)
    for si, sent in enumerate(common.TEST_SENTENCES):   # the split IS the original graph
        ids = common.encode(sent)
        want = reference._inference(*common.fs2_inputs(ids, speaker=si % 10).values())[1].numpy()
        got, _ = tf_fs2(split, ids, si % 10, common.ones_masks(ids.shape[1]))
        assert got.shape == want.shape and np.abs(got - want).max() < 1e-3, \
            f"split model != _inference on '{sent[:30]}'"
    print("  split (masks=1) == the fork's _inference on all test sentences ✓")

    encoder32, decoder32 = convert_fs2(split)
    encoder8, decoder8 = int8_weights(encoder32), int8_weights(decoder32)

    # Conversion is exact for a given noise draw (fp32), and the masks are live.
    for si, sent in enumerate(common.TEST_SENTENCES):
        ids = common.encode(sent)
        masks = common.dropout_masks(ids.shape[1], rng)
        want, want_frames = tf_fs2(split, ids, si % 10, masks)
        got, got_frames = common.coreml_fs2(encoder32, decoder32, ids, si % 10, masks)
        assert np.array_equal(want_frames, got_frames), f"durations differ on '{sent[:30]}'"
        err = float(np.abs(got - want).mean())
        assert err < 1e-3, f"Core ML fp32 != TF with the same masks on '{sent[:30]}': MAE {err}"
    print("  Core ML fp32 == TF for the same dropout masks (MAE < 1e-3, identical durations) ✓")

    ids = common.encode(common.TEST_SENTENCES[1])
    n = ids.shape[1]
    det_a, _ = common.coreml_fs2(encoder8, decoder8, ids, 0, common.ones_masks(n))
    det_b, _ = common.coreml_fs2(encoder8, decoder8, ids, 0, common.ones_masks(n))
    sto_a, _ = common.coreml_fs2(encoder8, decoder8, ids, 0, common.dropout_masks(n, rng))
    sto_b, _ = common.coreml_fs2(encoder8, decoder8, ids, 0, common.dropout_masks(n, rng))
    assert np.array_equal(det_a, det_b), "all-ones masks must be deterministic"
    assert sto_a.shape != sto_b.shape or not np.array_equal(sto_a, sto_b), \
        "different dropout masks gave identical output: the noise inputs are dead"
    assert sto_a.shape != det_a.shape or not np.array_equal(sto_a, det_a), "dropout masks have no effect"
    print("  shipping int8 model: stochastic with random masks, deterministic with ones ✓")

    enc_sample = common.encoder_feeds(ids, 3, common.dropout_masks(n, rng))
    dec_sample = {"hidden": rng.normal(size=(1, 300, H)).astype(np.float32), "speaker_ids": np.array([3], np.int32)}
    outputs_doc = {"mel": "Normalized log-mel [1,T,80] for HiFi-GAN"}
    decoder_doc = {"hidden": "Length-regulated encoder output (each symbol repeated by its frame count)",
                   "speaker_ids": "Voice index 0-9 (same as the encoder's)"}
    save(describe(encoder8, "FastSpeech2 encoder + variance predictors (Estonian, 10 voices)",
                  ENCODER_DOC, ENCODER_OUT_DOC, "int8 weights (conv/linear/matmul), fp32 compute"),
         "fastspeech2-est.encoder", enc_sample)
    save(describe(decoder8, "FastSpeech2 decoder + postnet (Estonian, 10 voices)",
                  decoder_doc, outputs_doc, "int8 weights (conv/linear/matmul), fp32 compute"),
         "fastspeech2-est.decoder", dec_sample)
    save(encoder32, "fastspeech2-est.encoder.fp32", enc_sample)
    save(decoder32, "fastspeech2-est.decoder.fp32", dec_sample)
    encoder16, decoder16 = convert_fs2(split, ct.precision.FLOAT16)
    save(encoder16, "fastspeech2-est.encoder.fp16", enc_sample)
    save(decoder16, "fastspeech2-est.decoder.fp16", dec_sample)

    print("HiFi-GAN v2 (shipped tflite -> Keras -> MIL, static 160 frames):")
    hifigan = load_hifigan_v2()
    voc32 = hifigan_mil(hifigan, ct.precision.FLOAT32)
    voc16 = hifigan_mil(hifigan, ct.precision.FLOAT16)
    mels = [rng.normal(-1, 1.5, size=(1, VOCODER_FRAMES, 80)).astype(np.float32) for _ in range(3)]
    for mel in mels:
        want = hifigan.inference_tflite(tf.constant(mel)).numpy().reshape(1, -1)
        got = voc32.predict({"mel": mel})["audio"]
        snr = 10 * np.log10((want ** 2).sum() / ((want - got) ** 2).sum())
        assert snr > 80, f"Core ML vocoder (CPU, fp32) SNR {snr:.1f} dB vs the Keras model"
    print("  Core ML fp32 vocoder == the shipped tflite (CPU, SNR > 80 dB) ✓")
    save(describe(voc32, "HiFi-GAN v2 vocoder, 160-frame chunks, 22.05 kHz",
                  {"mel": "Normalized log-mel chunk [1,160,80]"},
                  {"audio": "Waveform [1,40960] (256 samples per frame), -1..1"}, "fp32"),
         "hifigan-est.v2", {"mel": mels[0]})
    save(voc16, "hifigan-est.v2.fp16", {"mel": mels[0]})
    print(f"Copy the three shipping .mlpackage directories from {COREML_DIR} to apple/Models/.")


if __name__ == "__main__":
    main()
