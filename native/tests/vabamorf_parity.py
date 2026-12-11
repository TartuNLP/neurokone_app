"""Parity check: nknorm's Vabamorf facade vs. EstNLTK's Vabamorf wrapper.

Runs the same whitespace-tokenised sentences through
  (a) estnltk.vabamorf.morf.Vabamorf.analyze()/synthesize()  (reference)
  (b) the host build of native/tools/nkmorph                  (ours)
and reports every sentence / synthesis request whose output differs.

Usage (any Python env with estnltk 1.7.x installed):
  python native/tests/vabamorf_parity.py BUILD_DIR CORPUS.txt [--limit N]

CORPUS.txt: one sentence per line; a `path|text|speaker` metadata file also
works (the text column is used). Exit status 0 = identical.
"""
import argparse
import json
import os
import subprocess
import sys

from estnltk.vabamorf.morf import Vabamorf, get_vm_lexicon_files

HERE = os.path.dirname(os.path.abspath(__file__))
DCT = os.path.join(HERE, '..', 'vabamorf', 'dct')
KEYS = ('root', 'lemma', 'ending', 'clitic', 'partofspeech', 'form')

# Inflection requests that tts_preprocess_et makes: numerals and ordinals in
# every case and number, plus a few nouns/adjectives it declines.
LEMMAS = ['null', 'üks', 'kaks', 'kolm', 'neli', 'viis', 'kuus', 'seitse',
          'kaheksa', 'üheksa', 'kümme', 'sada', 'tuhat', 'miljon', 'miljard',
          'esimene', 'teine', 'kolmas', 'neljas', 'viies', 'kümnes', 'sajas',
          'tuhandes', 'miljones', 'protsent', 'kraad', 'euro', 'sent', 'meeter',
          'kilomeeter', 'aasta', 'kell', 'number', 'lehekülg']
CASES = ['n', 'g', 'p', 'ill', 'in', 'el', 'all', 'ad', 'abl', 'tr', 'ter',
         'es', 'ab', 'kom', 'adt']


def read_corpus(path, limit):
    out = []
    with open(path, encoding='utf-8') as f:
        for line in f:
            line = line.rstrip('\n')
            if '|' in line:
                parts = line.split('|')
                if len(parts) < 2 or parts[1] == 'text':
                    continue
                line = parts[1]
            if line.strip():
                out.append(line.split())
            if limit and len(out) >= limit:
                break
    return out


def run_tool(build_dir, mode, stdin_text):
    tool = os.path.join(build_dir, 'nkmorph')
    res = subprocess.run(
        [tool, os.path.join(DCT, 'et.dct'), os.path.join(DCT, 'et3.dct'), mode],
        input=stdin_text, capture_output=True, text=True, check=True)
    return res.stdout.splitlines()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('build_dir')
    ap.add_argument('corpus')
    ap.add_argument('--limit', type=int, default=0)
    args = ap.parse_args()

    # Reference uses the SAME lexicon files as the native build.
    vm = Vabamorf(lex_path=os.path.join(DCT, 'et.dct'),
                  disamb_lex_path=os.path.join(DCT, 'et3.dct'))

    sentences = read_corpus(args.corpus, args.limit)
    ours = run_tool(args.build_dir, 'analyze',
                    '\n'.join(' '.join(s) for s in sentences) + '\n')
    assert len(ours) == len(sentences), (len(ours), len(sentences))

    bad = 0
    for words, our_line in zip(sentences, ours):
        ref = [{'text': w['text'],
                'analysis': [{k: a[k] for k in KEYS} for a in w['analysis']]}
               for w in vm.analyze(words)]
        if ref != json.loads(our_line):
            bad += 1
            if bad <= 5:
                print('ANALYSIS DIFF:', ' '.join(words))
                print('  ref:', json.dumps(ref, ensure_ascii=False)[:400])
                print('  our:', our_line[:400])
    print(f'analysis: {len(sentences) - bad}/{len(sentences)} sentences identical')

    requests = [(l, f'{n} {c}') for l in LEMMAS for n in ('sg', 'pl') for c in CASES]
    ours = run_tool(args.build_dir, 'synth',
                    '\n'.join(f'{l}\t{f}' for l, f in requests) + '\n')
    sbad = 0
    for (lemma, form), our_line in zip(requests, ours):
        ref = vm.synthesize(lemma, form)
        if ref != json.loads(our_line):
            sbad += 1
            if sbad <= 5:
                print(f'SYNTH DIFF: {lemma} {form}: ref={ref} our={our_line}')
    print(f'synthesis: {len(requests) - sbad}/{len(requests)} requests identical')
    return 1 if bad or sbad else 0


if __name__ == '__main__':
    sys.exit(main())
