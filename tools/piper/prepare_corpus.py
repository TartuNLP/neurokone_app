"""Convert the Estonian multi-speaker corpus into piper's training layout.

Input (flexible — point the flags at what the corpus dump provides):
  --metadata  CSV/TSV with one utterance per line: wav id/path, speaker, text
  --wav-dir   directory with the source wavs
Output:
  <out>/wav/*.wav           mono 22.05 kHz 16-bit PCM
  <out>/metadata.csv        piper format: `file.wav|speaker|text`

Text is passed through UNCHANGED — normalization happens in the app's
preprocessors at inference time, and training text should match what the
encoder will actually see (lowercase, 44-symbol alphabet). Use --verify-symbols
to fail on utterances containing characters outside the alphabet.
"""

import argparse
import csv
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "models"))
from common import SYMBOL_TO_ID  # noqa: E402  (the 44-symbol contract)


def resample(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["ffmpeg", "-loglevel", "error", "-y", "-i", str(src),
         "-ar", "22050", "-ac", "1", "-sample_fmt", "s16", str(dst)],
        check=True)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--metadata", required=True, type=Path)
    ap.add_argument("--wav-dir", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--delimiter", default="|")
    ap.add_argument("--columns", default="wav,speaker,text",
                    help="comma-separated column order in --metadata")
    ap.add_argument("--verify-symbols", action="store_true")
    args = ap.parse_args()

    cols = args.columns.split(",")
    out_rows, skipped = [], 0
    with open(args.metadata, newline="") as f:
        for row in csv.reader(f, delimiter=args.delimiter):
            rec = dict(zip(cols, row))
            text = rec["text"].strip().lower()
            if args.verify_symbols:
                unknown = {ch for ch in text if ch not in SYMBOL_TO_ID and ch != " "}
                if unknown:
                    skipped += 1
                    print(f"skip {rec['wav']}: unknown symbols {sorted(unknown)}")
                    continue
            src = args.wav_dir / rec["wav"]
            if not src.suffix:
                src = src.with_suffix(".wav")
            dst = args.out / "wav" / src.name
            resample(src, dst)
            out_rows.append(f"{src.name}|{rec['speaker']}|{text}")

    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "metadata.csv").write_text("\n".join(out_rows) + "\n")
    print(f"wrote {len(out_rows)} utterances to {args.out} ({skipped} skipped)")


if __name__ == "__main__":
    main()
