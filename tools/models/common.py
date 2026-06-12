"""Shared paths, the Estonian symbol table, and tiny helpers for the model pipeline.

The symbol table and speaker order are the cross-platform contract (see CLAUDE.md);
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
