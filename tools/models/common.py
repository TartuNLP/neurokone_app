"""Shared paths, the Estonian symbol table, and tiny helpers for the model pipeline.

The symbol table and speaker order are the cross-platform contract;
they must match lib/synth/text_encoder.dart, Encoder.java and Encoder.swift exactly.
"""

import json
import os
from pathlib import Path

import numpy as np

REPO_ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = Path(__file__).resolve().parent / "out"

# Original training artifacts (override via env when they move).
ORIGINALS_DIR = Path(os.environ.get("NEUROKONE_ORIGINALS", Path.home() / "Downloads" / "Original_models"))
TFTTS_DIR = Path(os.environ.get("NEUROKONE_TFTTS", Path.home() / "Desktop" / "projects" / "tts" / "TensorFlowTTS"))

FS2_H5 = ORIGINALS_DIR / "fs2.v2_0-8k-bs10-200k.h5"
FS2_YML = ORIGINALS_DIR / "fs2.v2_0-8k-bs10-200k.yml"
HIFIGAN_H5 = ORIGINALS_DIR / "hifigan-generator-0-8k-1320k-finetuned-400k_balanced.h5"
HIFIGAN_YML = ORIGINALS_DIR / "hifigan-generator-0-8k-1320k-finetuned-400k_balanced.yml"
MAPPER_JSON = ORIGINALS_DIR / "estonian_mapper.json"

ORIG_FS2_TFLITE = REPO_ROOT / "assets" / "fastspeech2-est.tflite"
ORIG_HIFIGAN_TFLITE = REPO_ROOT / "assets" / "hifigan-est.v2.tflite"

SAMPLE_RATE = 22050

# Identical to Encoder.SYMBOLS in the app (44 entries; 'pad' and 'eos' are
# multi-char sentinels, everything else single characters).
SYMBOLS = [
    "pad", "-", " ", "!", '"', "'", ",", ".", ":", ";", "?",
    "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m",
    "n", "o", "p", "q", "r", "s", "š", "t", "u", "v", "w", "õ", "ä",
    "ö", "ü", "x", "y", "z", "ž", "eos",
]
SYMBOL_TO_ID = {s: i for i, s in enumerate(SYMBOLS)}
EOS_ID = SYMBOL_TO_ID["eos"]

SPEAKERS = ["Mari", "Tambet", "Liivika", "Kalev", "Kylli", "Meelis", "Albert", "Indrek", "Vesta", "Peeter"]

# Already-normalized text (the app's Processor handles raw text; models only
# ever see these symbols). Mix of short and >120-char clauses.
TEST_SENTENCES = [
    "tere tulemast.",
    "see on eestikeelse kõnesünteesi katse.",
    "kas sa kuuled mind selgelt?",
    "homme tuleb ilus ilm, päike paistab ja linnud laulavad puude otsas terve päeva.",
    "kõnesüntesaator peab suutma lugeda ka väga pikki lauseid ilma katkestusteta, "
    "sest ekraanilugeja kasutajad kuulavad sageli tervet artiklit järjest ning iga "
    "paus vales kohas teeb kuulamise väsitavaks.",
    "šokolaad ja žürii on võõrsõnad.",
    "üks, kaks, kolm, neli, viis.",
    "härra õunapuu sõi õhtul ühe väikese õuna.",
]


def assert_mapper_matches() -> None:
    """The checkpoint's mapper must agree with the app's symbol table."""
    mapper = json.loads(MAPPER_JSON.read_text())
    sym2id = {s: int(i) for s, i in mapper["symbol_to_id"].items()}
    assert sym2id == SYMBOL_TO_ID, "estonian_mapper.json disagrees with app symbol table"
    speakers = sorted(mapper["speakers_map"], key=mapper["speakers_map"].get)
    assert speakers == SPEAKERS, f"speaker order mismatch: {speakers}"


def encode(text: str) -> np.ndarray:
    """Char→id encoding as the app's Encoder does it (unknown chars dropped), + eos."""
    ids = [SYMBOL_TO_ID[ch] for ch in text if ch in SYMBOL_TO_ID]
    ids.append(EOS_ID)
    return np.asarray([ids], dtype=np.int32)


def fs2_inputs(ids: np.ndarray, speaker: int = 0, speed: float = 1.0,
               f0: float = 1.0, energy: float = 1.0) -> dict:
    return {
        "input_ids": ids,
        "speaker_ids": np.asarray([speaker], np.int32),
        "speed_ratios": np.asarray([speed], np.float32),
        "f0_ratios": np.asarray([f0], np.float32),
        "energy_ratios": np.asarray([energy], np.float32),
    }


def run_tflite(interpreter, feeds: dict, output_names: dict | None = None) -> dict:
    """Run a tflite interpreter with named feeds; returns {name: array} for all outputs."""
    # Converters mangle names ("serving_default_energy_ratios:0") and reorder
    # inputs, so match each feed key by substring and fail loudly on ambiguity.
    details = interpreter.get_input_details()
    input_details = {}
    for name in feeds:
        matches = [d for d in details if name in d["name"]]
        assert len(matches) == 1, f"can't match input '{name}' among {[d['name'] for d in details]}"
        input_details[name] = matches[0]
    for name, arr in feeds.items():
        d = input_details[name]
        if list(d["shape"]) != list(arr.shape):
            interpreter.resize_tensor_input(d["index"], arr.shape)
    interpreter.allocate_tensors()
    for name, arr in feeds.items():
        interpreter.set_tensor(input_details[name]["index"], arr)
    interpreter.invoke()
    return {d["name"]: interpreter.get_tensor(d["index"]) for d in interpreter.get_output_details()}


def write_wav(path: Path, audio: np.ndarray) -> None:
    import soundfile as sf
    path.parent.mkdir(parents=True, exist_ok=True)
    sf.write(str(path), np.asarray(audio, np.float32).reshape(-1), SAMPLE_RATE)


# ---- Core ML (Apple extensions): the Swift pipeline, mirrored for 05/06 ----
# FastSpeech2 ships as two Core ML models with the length regulator in Swift
# (apple/Shared/FastSpeechModel.swift); HiFi-GAN takes fixed 160-frame chunks
# (apple/Shared/Synthesizer.swift). Keep these helpers in step with the Swift.

FS2_HIDDEN = 256          # encoder_hidden_size: width of hidden and the dropout masks
MAX_POSITIONS = 2048      # max_position_embeddings: bounds symbols and frames per call
VOCODER_CHUNK = 160       # frames per vocoder call (the model's static input)
VOCODER_OVERLAP = 16      # frames shared by neighbouring chunks, crossfaded
HOP_SIZE = 256            # audio samples per mel frame


def length_regulate(hidden, durations, speed=1.0):
    """Between the two FastSpeech2 models: frames_i = round_half_even(
    durations_i / sqrt(speed)); hidden_i repeated frames_i times."""
    speed_ratio = np.float32(1.0) / np.sqrt(np.float32(speed))
    frames = np.round(durations.reshape(-1) * speed_ratio).astype(np.int64)   # half-to-even, like tf.round
    regulated = np.repeat(hidden.reshape(-1, FS2_HIDDEN), frames, axis=0)[None]
    return regulated.astype(np.float32), frames


def dropout_masks(n, rng):
    """The inference-time Dropout(0.5) noise as Swift draws it: every element
    of both [1, n, 256] masks is 0 or 2 with probability 1/2."""
    return tuple((rng.random((1, n, FS2_HIDDEN)) >= 0.5).astype(np.float32) * 2 for _ in range(2))


def ones_masks(n):
    """All-ones masks: the deterministic twin."""
    one = np.ones((1, n, FS2_HIDDEN), np.float32)
    return one, one


def encoder_feeds(ids, speaker, masks, f0=1.0, energy=1.0):
    return {"input_ids": np.asarray(ids, np.int32), "speaker_ids": np.array([speaker], np.int32),
            "f0_ratios": np.array([f0], np.float32), "energy_ratios": np.array([energy], np.float32),
            "f0_dropout_mask": masks[0], "energy_dropout_mask": masks[1]}


def coreml_fs2(encoder, decoder, ids, speaker, masks, speed=1.0):
    """encoder -> length regulation -> decoder. Returns (mel [1,T,80], frames per symbol)."""
    out = encoder.predict(encoder_feeds(ids, speaker, masks))
    regulated, frames = length_regulate(out["hidden"], out["durations"], speed)
    if regulated.shape[1] == 0:
        return np.zeros((1, 0, 80), np.float32), frames
    mel = decoder.predict({"hidden": regulated, "speaker_ids": np.array([speaker], np.int32)})["mel"]
    return mel, frames


def vocode_chunked(mel, run_chunk):
    """Synthesizer.swift's vocoding: fixed 160-frame windows every 144 frames,
    the last window aligned to the end of the mel (never padded), each overlap
    linearly crossfaded. A mel shorter than one window is padded by repeating
    its last frame and the padding's audio is dropped.
    run_chunk: [1, 160, 80] float32 -> 160*256 samples."""
    mel = np.asarray(mel, np.float32).reshape(1, -1, 80)
    frames = mel.shape[1]
    if frames == 0:
        return np.zeros(0, np.float32)
    if frames <= VOCODER_CHUNK:
        padded = np.pad(mel, ((0, 0), (0, VOCODER_CHUNK - frames), (0, 0)), mode="edge")
        return np.asarray(run_chunk(padded), np.float32).reshape(-1)[:frames * HOP_SIZE]
    starts = list(range(0, frames - VOCODER_CHUNK, VOCODER_CHUNK - VOCODER_OVERLAP)) + [frames - VOCODER_CHUNK]
    audio = np.asarray(run_chunk(np.ascontiguousarray(mel[:, :VOCODER_CHUNK])), np.float32).reshape(-1)
    previous_end = VOCODER_CHUNK
    for start in starts[1:]:
        chunk = np.asarray(run_chunk(np.ascontiguousarray(mel[:, start:start + VOCODER_CHUNK])),
                           np.float32).reshape(-1)
        overlap = (previous_end - start) * HOP_SIZE
        ramp = np.arange(overlap, dtype=np.float32) / np.float32(max(overlap - 1, 1))
        audio[-overlap:] = audio[-overlap:] * (1 - ramp) + chunk[:overlap] * ramp
        audio = np.concatenate([audio, chunk[overlap:]])
        previous_end = start + VOCODER_CHUNK
    return audio
