"""Parity check: nk_split() / nk_sentences_json() vs. EstNLTK's sentences.

Runs every text of a corpus through
  (a) EstNLTK 1.7.4: Text(text).tag_layer('sentences') (default
      SentenceTokenizer: NLTK Punkt, Estonian model, plus EstNLTK's fixes),
  (b) the host build of native/tools/nkmorph (`sentences` and `split` modes),
and compares the sentence spans exactly. It also checks that nk_split()'s
strings partition the text as documented (each sentence runs to the next
one's first word, stripped), and, with --baseline, how far the apps' old
regex splitter (SentProcessor) is from EstNLTK.

Usage (Python env with estnltk 1.7.x):
  python native/tests/sentence_parity.py BUILD_DIR CORPUS
      [--lines] [--limit N] [--show K] [--report FILE] [--baseline]
CORPUS: texts separated by NUL bytes (they may contain newlines), or with
--lines one text per line. Exit status 0 = identical spans everywhere.
Keep corpora and reports out of the repository.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time

import estnltk

HERE = os.path.dirname(os.path.abspath(__file__))
DCT = os.path.join(HERE, '..', 'vabamorf', 'dct')

# The apps' old splitter (SentProcessor.splitSentences without clauses).
OLD = re.compile(r'[.!?]((((" )| |( "))(?![a-zäöüõšž]))|("?$))')


def old_split(text):
    out, cur = [], 0
    while cur < len(text):
        m = OLD.search(text, cur)
        if not m:
            break
        out.append((cur, m.start() + 1))
        cur = m.end()
    if cur < len(text):
        out.append((cur, len(text)))
    return [s for s in out if text[s[0]:s[1]].strip()]


def first_alnum(text, i):
    while i < len(text) and not text[i].isalnum():
        i += 1
    return i


def boundaries(text, spans):
    """Sentence starts after the first, moved to the next letter or digit so
    that the old splitter (which eats a quote after the period) compares."""
    return {first_alnum(text, s) for s, _ in spans[1:]}


def partition(text, spans):
    out = []
    for i, (s, _) in enumerate(spans):
        a = 0 if i == 0 else s
        b = spans[i + 1][0] if i + 1 < len(spans) else len(text)
        out.append(text[a:b].strip())
    return out


def run_tool(build_dir, mode, texts):
    tool = os.path.join(build_dir, 'nkmorph')
    cmd = [tool, os.path.join(DCT, 'et.dct'), os.path.join(DCT, 'et3.dct'), mode]
    proc = subprocess.run(cmd, input='\0'.join(texts).encode('utf-8'),
                          capture_output=True, check=True)
    lines = proc.stdout.decode('utf-8').split('\n')[:-1]
    assert len(lines) == len(texts), (mode, len(lines), len(texts))
    return lines, proc.stderr.decode('utf-8').strip()


def context(text, pos, width=60):
    a = max(0, pos - width)
    return (text[a:pos] + ' ‖ ' + text[pos:pos + width]).replace('\n', '⏎')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('build_dir')
    ap.add_argument('corpus')
    ap.add_argument('--lines', action='store_true', help='one text per line')
    ap.add_argument('--limit', type=int, default=0)
    ap.add_argument('--show', type=int, default=10)
    ap.add_argument('--report')
    ap.add_argument('--baseline', action='store_true',
                    help='also measure the old regex splitter against EstNLTK')
    args = ap.parse_args()

    with open(args.corpus, encoding='utf-8') as f:
        data = f.read()
    if args.lines:
        texts = [t for t in data.split('\n') if t.strip()]
    else:
        texts = [t for t in data.split('\0') if t.strip()]
    texts = [t.replace('\0', ' ') for t in texts]
    if args.limit:
        texts = texts[:args.limit]

    def reference(t):
        try:
            return [(s.start, s.end) for s in estnltk.Text(t).tag_layer('sentences').sentences]
        except Exception:  # nknorm must fail on the same inputs
            return None

    t0 = time.time()
    ref = [reference(t) for t in texts]
    t_ref = time.time() - t0
    port_lines, timing = run_tool(args.build_dir, 'sentences', texts)
    split_lines, split_timing = run_tool(args.build_dir, 'split', texts)

    n_sent = sum(len(r) for r in ref if r is not None)
    n_raise = sum(r is None for r in ref)
    diffs, split_bad, errors = [], [], 0
    old_extra = old_missing = old_docs = 0
    for i, (text, r) in enumerate(zip(texts, ref)):
        port = None if port_lines[i] == 'null' else [tuple(x) for x in json.loads(port_lines[i])]
        if r is None:
            if port is not None:
                diffs.append((i, 'reference raised', port))
            if not split_lines[i].startswith('!ERROR'):
                split_bad.append((i, 'reference raised, nk_split did not'))
            continue
        if port is None:
            errors += 1
            diffs.append((i, 'error', None))
        elif port != r:
            diffs.append((i, r, port))
        if split_lines[i].startswith('!ERROR'):
            split_bad.append((i, split_lines[i]))
        elif json.loads(split_lines[i]) != partition(text, r):
            split_bad.append((i, 'partition differs'))
        if args.baseline and r is not None:
            be, bo = boundaries(text, r), boundaries(text, old_split(text))
            old_extra += len(bo - be)
            old_missing += len(be - bo)
            old_docs += bool(be ^ bo)

    out = []
    out.append('%d texts, %d chars, %d EstNLTK sentences, EstNLTK raised on %d (%.1f s)'
               % (len(texts), sum(len(t) for t in texts), n_sent, n_raise, t_ref))
    out.append('nk_sentences_json: ' + timing)
    out.append('nk_split:          ' + split_timing)
    out.append('span differences: %d texts (%d errors); nk_split partition differences: %d'
               % (len(diffs), errors, len(split_bad)))
    if args.baseline:
        out.append('old splitter vs EstNLTK: %d texts differ; %d cuts EstNLTK does not make, '
                   '%d EstNLTK cuts missing' % (old_docs, old_extra, old_missing))
    for i, r, port in diffs[:args.show]:
        text = texts[i]
        out.append('--- text %d' % i)
        if r in ('error', 'reference raised'):
            out.append('  ' + ('nknorm raised' if r == 'error' else 'only EstNLTK raised'))
            continue
        rs, ps = set(r), set(port)
        for s in sorted(rs - ps):
            out.append('  EstNLTK only %s: %s' % (s, context(text, s[1])))
        for s in sorted(ps - rs):
            out.append('  nknorm only  %s: %s' % (s, context(text, s[1])))
    for i, why in split_bad[:args.show]:
        out.append('--- nk_split text %d: %s' % (i, why))
    report = '\n'.join(out)
    print(report)
    if args.report:
        with open(args.report, 'w', encoding='utf-8') as f:
            f.write(report + '\n')
    sys.exit(1 if diffs or split_bad else 0)


if __name__ == '__main__':
    main()
