"""Parity check: nk_normalize() vs. tts_preprocess_et.convert_sentence().

Runs every sentence of a corpus through
  (a) the Python reference (tts_preprocess_et 1.1.0 on EstNLTK 1.7.4), and
  (b) the host build of native/tools/nkmorph (`layers` mode),
then compares layer by layer, so a difference is reported at the first
stage where it appears:
  pre      pre_process() output
  compound EstNLTK compound_tokens (spans, types, normalized forms)
  words    words layer (spans, normalized forms)
  morph    morph_analysis after post-analysis, disambiguation, reordering
  out      final convert_sentence() output

The port treats each input as ONE sentence (the TTS engines split sentences
themselves), so the reference is run with EstNLTK's sentence tokenizer
replaced by a single sentence span ("one-sentence reference"). The script
also reports how often that differs from plain convert_sentence() ("full
reference") -- an expected, product-level difference, not a port bug.

Usage (Python env with estnltk 1.7.x + tts_preprocess_et 1.1.0):
  python native/tests/normalize_parity.py BUILD_DIR CORPUS.txt
      [--limit N] [--acc] [--model] [--show K] [--report FILE] [--upstream]
CORPUS.txt: one sentence per line. Exit status 0 = no port differences.
Keep corpora and reports out of the repository.
"""
import argparse
import inspect
import json
import os
import re
import subprocess
import sys
import time

import estnltk
from estnltk import Layer
from estnltk.taggers import (CompoundTokenTagger, SentenceTokenizer,
                             TokensTagger, VabamorfTagger, WordTagger)

import tts_preprocess_et.convert as conv

# nknorm's one deliberate change to tts_preprocess_et 1.1.0: pre_process()
# joins every group of a space-grouped number. Upstream joins only the first
# pair ("1 374 687" -> "1374 687", read as two numbers). The same change is
# applied to the reference unless --upstream is given.
GROUPING_OLD = r"sentence = re.sub(r'(?<![0-9\-])([0-9]{1,3}) ([0-9]{3})(?!\d)', r'\g<1>\g<2>', sentence)"
GROUPING_NEW = (r"sentence = re.sub(r'(?<![0-9\-])([0-9]{1,3})((?: [0-9]{3})+)(?!\d)', "
                r"lambda m: m.group(1) + m.group(2).replace(' ', ''), sentence)")


def join_all_digit_groups():
    src = inspect.getsource(conv.pre_process)
    assert src.count(GROUPING_OLD) == 1, 'tts_preprocess_et changed: update GROUPING_OLD'
    exec(compile(src.replace(GROUPING_OLD, GROUPING_NEW), conv.__file__, 'exec'), conv.__dict__)


HERE = os.path.dirname(os.path.abspath(__file__))
DCT = os.path.join(HERE, '..', 'vabamorf', 'dct')

TOK, CT, WT, ST, VM = (TokensTagger(), CompoundTokenTagger(), WordTagger(),
                       SentenceTokenizer(), VabamorfTagger())


def build(s, one_sentence):
    t = estnltk.Text(s)
    TOK.tag(t)
    CT.tag(t)
    WT.tag(t)
    if one_sentence:
        layer = Layer('sentences', text_object=t, enveloping='words', ambiguous=False)
        layer.add_annotation([w for w in t.words])
        t.add_layer(layer)
    else:
        ST.tag(t)
    VM.tag(t)
    return t


class OneSentenceText:
    """Stands in for estnltk.Text inside tts_preprocess_et.convert."""

    def __init__(self, s):
        self.s = s

    def tag_layer(self, _name):
        return build(self.s, one_sentence=True)


def model_text(s, acc, convert):
    """TensorFlowTTS est/prepare_wavs_grids_multi_speaker.py lines 83-92, then
    EstProcessor's basic_cleaners and symbol filter (= NK_MODEL_TEXT)."""
    new_sent = s.replace(' jr', ' juunior').replace('\u00e6', '\u00e4').replace('&', ' ja ').replace('*', ' ')
    new_sent = convert(new_sent, acc)
    new_sent = new_sent.replace('\u2265', ' suurem võrdne ').replace('\u0110', 'D').replace('\u00ed', 'i').replace('\u00e9', 'e').replace('\u00c9', 'E').replace('\u0142', 'l')
    new_sent = new_sent.replace('\u00ad', '-').replace('-', ' - ').replace('\u2013', ' - ').replace('\u2014', ' - ').replace('\u2014', ' - ').replace('\u2212', ' - ')
    new_sent = new_sent.replace('\u2026', ',').replace('(', '').replace(')', '').replace('[...]', ',').replace('...', ',')
    new_sent = new_sent.replace('\u201e', '"').replace('\u201c', '"').replace('\u201d', '"').replace('\u00ab', '"').replace('\u00bb', '"').replace(', ,', ',').replace(',,', ',').replace('\u2019', "'")
    new_sent = new_sent.replace('[', ' ').replace(']', ' ').replace('\u200b', '').replace('\u200b', '').replace('\ufeff', '').replace('\\', '')
    new_sent = ' '.join(new_sent.split())
    new_sent = new_sent.replace('.,', ',').replace(',.', '.').replace(' ,', ',').replace(' .', '.').replace(', "', ',"').strip()
    new_sent = new_sent.replace('dArc', 'deArc').replace('dHotel', 'deHotel')
    new_sent = re.sub(r'\s+', ' ', new_sent.lower())
    symbols = set('- !"\',.:;?abcdefghijklmnopqrsštuvwõäöüxyzž')
    return ''.join(c for c in new_sent if c in symbols)


def reference(s, acc, model=False):
    rec = {}
    try:
        pre = conv.pre_process(s, acc)
    except Exception as e:  # noqa: BLE001 - mirror any failure
        return {'pre': None, 'error': type(e).__name__}
    rec['pre'] = pre
    try:
        t = build(pre, one_sentence=True)
        rec['compound_tokens'] = [
            {'start': c.start, 'end': c.end, 'type': list(c.annotations[0].type),
             'normalized': c.annotations[0].normalized} for c in t.compound_tokens]
        words = []
        for w, m in zip(t.words, t.morph_analysis):
            nf = w.annotations[0].normalized_form
            analyses = []
            for a in m.annotations:
                if a.lemma is None and a.root is None:
                    analyses.append(None)
                    continue
                analyses.append({k: getattr(a, k) for k in ('lemma', 'root', 'ending', 'clitic',
                                                   'form', 'partofspeech',
                                                   'normalized_text')})
            words.append({'start': w.start, 'end': w.end, 'text': w.text,
                          'normalized': nf, 'analysis': analyses})
        rec['words'] = words
    except Exception as e:  # noqa: BLE001
        rec['compound_tokens'] = rec['words'] = None
        rec['error'] = type(e).__name__
    run = (lambda x, a: model_text(x, a, conv.convert_sentence)) if model else conv.convert_sentence
    conv.Text = OneSentenceText
    try:
        rec['out'] = run(s, acc)
    except Exception as e:  # noqa: BLE001
        rec['out'] = None
        rec['error'] = type(e).__name__
    conv.Text = estnltk.Text
    try:
        rec['full'] = run(s, acc)
    except Exception as e:  # noqa: BLE001
        rec['full'] = None
    return rec


def first_diff(ref, ours, model=False):
    if model:  # layers are computed on different inputs; compare the result
        return 'out' if ref.get('out') != ours.get('out') else None
    if ref.get('pre') != ours.get('pre'):
        return 'pre'
    if ref.get('compound_tokens') != ours.get('compound_tokens'):
        return 'compound'
    rw, ow = ref.get('words'), ours.get('words')
    strip = lambda ws: None if ws is None else [  # noqa: E731
        {k: w[k] for k in ('start', 'end', 'text', 'normalized')} for w in ws]
    if strip(rw) != strip(ow):
        return 'words'
    if rw != ow:
        return 'morph'
    if ref.get('out') != ours.get('out'):
        return 'out'
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('build_dir')
    ap.add_argument('corpus')
    ap.add_argument('--limit', type=int, default=0)
    ap.add_argument('--acc', action='store_true')
    ap.add_argument('--model', action='store_true',
                    help='compare NK_MODEL_TEXT output with the training text pipeline')
    ap.add_argument('--show', type=int, default=5)
    ap.add_argument('--report')
    ap.add_argument('--upstream', action='store_true',
                    help='compare with unmodified tts_preprocess_et (see GROUPING_OLD)')
    args = ap.parse_args()
    if not args.upstream:
        join_all_digit_groups()

    with open(args.corpus, encoding='utf-8') as f:
        lines = [l.rstrip('\n') for l in f if l.strip()]
    if args.limit:
        lines = lines[:args.limit]

    # EstNLTK's Vabamorf instance switches strict abbreviation analysis off
    # on its first guessing call; warm it up so the first sentence sees the
    # same steady state as nknorm (see morph.cpp).
    conv.convert_sentence('Tere.')

    t0 = time.time()
    refs = [reference(s, args.acc, args.model) for s in lines]
    t_ref = time.time() - t0

    tool = os.path.join(args.build_dir, 'nkmorph')
    cmd = [tool, os.path.join(DCT, 'et.dct'), os.path.join(DCT, 'et3.dct'), 'layers']
    if args.acc:
        cmd.append('--acc')
    if args.model:
        cmd.append('--model')
    t0 = time.time()
    proc = subprocess.run(cmd, input='\n'.join(lines) + '\n', capture_output=True,
                          text=True, encoding='utf-8', check=True)
    t_ours = time.time() - t0
    ours = [json.loads(l) for l in proc.stdout.splitlines()]
    assert len(ours) == len(lines), (len(ours), len(lines))

    counts = {}
    examples = {}
    errors_ref = errors_ours = 0
    full_diff = []
    for s, r, o in zip(lines, refs, ours):
        if r.get('out') is None:
            errors_ref += 1
        if o.get('out') is None:
            errors_ours += 1
        if r.get('out') != r.get('full'):
            full_diff.append((s, r.get('full'), r.get('out')))
        stage = first_diff(r, o, args.model)
        if stage:
            counts[stage] = counts.get(stage, 0) + 1
            examples.setdefault(stage, []).append((s, r, o))

    out = []
    out.append(f'corpus {args.corpus}: {len(lines)} sentences, accessibility={args.acc}, '
               f'model_text={args.model}')
    out.append(f'time: reference {t_ref:.1f} s ({1000 * t_ref / max(1, len(lines)):.2f} ms/sent, '
               f'incl. layer dump + 2 conversions), nknorm {t_ours:.1f} s '
               f'({1000 * t_ours / max(1, len(lines)):.2f} ms/sent, incl. layer dump)')
    out.append(f'reference failures: {errors_ref}, nknorm failures: {errors_ours}')
    total = sum(counts.values())
    out.append(f'PORT DIFFERENCES: {total} '
               + (', '.join(f'{k} {v}' for k, v in sorted(counts.items())) if counts else ''))
    out.append(f'one-sentence vs full reference (expected, not a port bug): {len(full_diff)}')
    for stage in ('pre', 'compound', 'words', 'morph', 'out'):
        for s, r, o in examples.get(stage, [])[:args.show]:
            out.append(f'\n[{stage}] IN : {s}')
            if stage == 'pre':
                out.append(f'  REF: {r.get("pre")}\n  OUR: {o.get("pre")}')
            elif stage == 'compound':
                out.append(f'  REF: {r.get("compound_tokens")}\n  OUR: {o.get("compound_tokens")}')
            elif stage in ('words', 'morph'):
                rw, ow = r.get('words') or [], o.get('words') or []
                for i in range(max(len(rw), len(ow))):
                    a = rw[i] if i < len(rw) else None
                    b = ow[i] if i < len(ow) else None
                    if a != b:
                        out.append(f'  word {i}\n  REF: {a}\n  OUR: {b}')
                        break
                if r.get('error') or o.get('error'):
                    out.append(f'  errors: ref {r.get("error")}, ours {o.get("error")}')
            else:
                out.append(f'  REF: {r.get("out")}\n  OUR: {o.get("out")}')
                if o.get('error'):
                    out.append(f'  our error: {o.get("error")}')
    for s, full, one in full_diff[:args.show]:
        out.append(f'\n[one-sentence] IN : {s}\n  FULL: {full}\n  ONE : {one}')
    text = '\n'.join(out)
    print(text)
    if args.report:
        with open(args.report, 'w', encoding='utf-8') as f:
            f.write(text + '\n')
    return 1 if total else 0


if __name__ == '__main__':
    sys.exit(main())
