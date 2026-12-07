"""Generates the tables nknorm's C++ port of tts_preprocess_et needs, from the
reference Python environment itself, so the port cannot drift from it:

  nknorm/src/gen/unicode_tables.inc  CPython 3.11 str-method data (case maps,
                                     isupper/isalpha/... flags) and the
                                     NFD-and-drop-Mn map of simplify_unicode()
  nknorm/src/gen/estnltk_rules.inc   EstNLTK's CompoundTokenTagger patterns
                                     (1st and 2nd level), verbatim
  nknorm/src/gen/data.inc            tts_preprocess_et names.txt, EstNLTK's
                                     analysis reorderings, postag frequencies
                                     and number-analysis rules

Run with the reference interpreter (Python 3.11 with estnltk 1.7.4 and
tts_preprocess_et 1.1.0):
  python -I native/tools/gen_tables.py

It also checks the assumptions the C++ regex translator makes about Python's
and the `regex` module's \\w and \\s, and fails if they do not hold.
"""
import csv
import inspect
import os
import pickle
import re
import sys
import unicodedata

import regex

import estnltk
import tts_preprocess_et
from estnltk.taggers.standard.text_segmentation import compound_token_tagger as ctt
from estnltk.taggers.standard.morph_analysis import postanalysis_tagger as pat
from estnltk.taggers.standard.morph_analysis import vm_analysis_reorderer as var

HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.join(HERE, '..', 'nknorm', 'src', 'gen')
MAX = 0x110000

# --------------------------------------------------------------------------
# Unicode
# --------------------------------------------------------------------------
# Property bits; keep in sync with nknorm/src/ustr.cpp.
(F_UPPER, F_LOWER, F_TITLE, F_ALPHA, F_DECIMAL, F_DIGIT, F_NUMERIC, F_SPACE,
 F_MN, F_CASE_IGNORABLE) = (1 << i for i in range(10))

# Case_Ignorable (used only for the final-sigma rule of str.lower()):
# Mn, Me, Cf, Lm, Sk plus Word_Break MidLetter/MidNumLet/Single_Quote.
_CI_EXTRA = {0x27, 0x2E, 0x3A, 0xB7, 0x387, 0x55F, 0x5F4, 0x2018, 0x2019,
             0x2024, 0x2027, 0xFE13, 0xFE52, 0xFE55, 0xFF07, 0xFF0E, 0xFF1A}


def char_flags(cp):
    if 0xD800 <= cp <= 0xDFFF:
        return 0
    c = chr(cp)
    cat = unicodedata.category(c)
    f = 0
    if c.isupper():
        f |= F_UPPER
    if c.islower():
        f |= F_LOWER
    if cat == 'Lt':
        f |= F_TITLE
    if c.isalpha():
        f |= F_ALPHA
    if c.isdecimal():
        f |= F_DECIMAL
    if c.isdigit():
        f |= F_DIGIT
    if c.isnumeric():
        f |= F_NUMERIC
    if c.isspace():
        f |= F_SPACE
    if cat == 'Mn':
        f |= F_MN
    if cat in ('Mn', 'Me', 'Cf', 'Lm', 'Sk') or cp in _CI_EXTRA:
        f |= F_CASE_IGNORABLE
    return f


def case_map(fn):
    out = []
    for cp in range(MAX):
        if 0xD800 <= cp <= 0xDFFF:
            continue
        c = chr(cp)
        m = fn(c)
        if m != c:
            out.append((cp, [ord(x) for x in m]))
    return out


def check_regex_classes():
    """The C++ translator rewrites \\w and \\s into explicit classes.
    Python re:  \\w = [\\p{L}\\p{N}_], \\s = PY_SPACE (str.isspace()).
    regex V0:   \\w = [\\p{Alphabetic}\\p{M}\\p{Nd}\\p{Pc}\\u200c\\u200d],
                \\s = White_Space.
    \\d is \\p{Nd} in all three engines and is left alone."""
    py_w, py_s, py_d = (re.compile(p) for p in (r'\w', r'\s', r'\d'))
    rx_w, rx_s, rx_d = (regex.compile(p, regex.V0) for p in (r'\w', r'\s', r'\d'))
    rx_w_expected = regex.compile(r'[\p{Alphabetic}\p{M}\p{Nd}\p{Pc}‌‍]', regex.V0)
    rx_ws = regex.compile(r'\p{White_Space}', regex.V0)
    rx_nd = regex.compile(r'\p{Nd}', regex.V0)
    bad = []
    for cp in range(MAX):
        if 0xD800 <= cp <= 0xDFFF:
            continue
        c = chr(cp)
        cat = unicodedata.category(c)
        if bool(py_w.match(c)) != (cat[0] in 'LN' or c == '_'):
            bad.append(('py \\w', hex(cp)))
        if bool(py_s.match(c)) != c.isspace():
            bad.append(('py \\s', hex(cp)))
        if bool(py_d.match(c)) != (cat == 'Nd'):
            bad.append(('py \\d', hex(cp)))
        if bool(rx_w.match(c)) != bool(rx_w_expected.match(c)):
            bad.append(('rx \\w', hex(cp)))
        if bool(rx_s.match(c)) != bool(rx_ws.match(c)):
            bad.append(('rx \\s', hex(cp)))
        if bool(rx_d.match(c)) != bool(rx_nd.match(c)):
            bad.append(('rx \\d', hex(cp)))
    if bad:
        sys.exit('regex class assumptions broken: %r' % bad[:20])
    py_space = [cp for cp in range(MAX) if not 0xD800 <= cp <= 0xDFFF and chr(cp).isspace()]
    rx_space = [cp for cp in range(MAX) if not 0xD800 <= cp <= 0xDFFF and rx_ws.match(chr(cp))]
    return py_space, rx_space


def ranges(cps):
    out = []
    for cp in cps:
        if out and out[-1][1] == cp - 1:
            out[-1][1] = cp
        else:
            out.append([cp, cp])
    return out


def class_text(cps):
    parts = []
    for a, b in ranges(cps):
        parts.append('\\x{%X}' % a if a == b else '\\x{%X}-\\x{%X}' % (a, b))
    return ''.join(parts)


def write_unicode():
    py_space, rx_space = check_regex_classes()
    runs, prev = [], None
    for cp in range(MAX):
        f = char_flags(cp)
        if f != prev:
            runs.append((cp, f))
            prev = f
    lower = case_map(str.lower)
    upper = case_map(str.upper)
    title = case_map(str.capitalize)  # first char of capitalize() = title case
    strip = []
    for cp in range(MAX):
        if 0xD800 <= cp <= 0xDFFF or 0xAC00 <= cp <= 0xD7A3:
            continue  # Hangul syllables: decomposed algorithmically in C++
        c = chr(cp)
        d = ''.join(x for x in unicodedata.normalize('NFD', c)
                    if unicodedata.category(x) != 'Mn')
        if d != c:
            strip.append((cp, [ord(x) for x in d]))
    path = os.path.join(GEN, 'unicode_tables.inc')
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write('// GENERATED by native/tools/gen_tables.py from Python %s '
                '(Unicode %s). Do not edit.\n\n'
                % (sys.version.split()[0], unicodedata.unidata_version))
        f.write('static const PropRun kPropRuns[] = {\n')
        for cp, fl in runs:
            f.write('  {0x%X, 0x%X},\n' % (cp, fl))
        f.write('};\n\n')
        for name, table in (('Lower', lower), ('Upper', upper), ('Title', title),
                            ('Strip', strip)):
            pool, entries = [], []
            for cp, m in table:
                entries.append((cp, len(pool), len(m)))
                pool.extend(m)
            f.write('static const char32_t k%sPool[] = {\n' % name)
            for i in range(0, len(pool), 12):
                f.write('  ' + ', '.join('0x%X' % x for x in pool[i:i + 12]) + ',\n')
            if not pool:
                f.write('  0,\n')
            f.write('};\n')
            f.write('static const MapEntry k%sMap[] = {\n' % name)
            for cp, off, n in entries:
                f.write('  {0x%X, %d, %d},\n' % (cp, off, n))
            f.write('};\n\n')
    # Regex classes for the translator (inside [...], without brackets).
    cpath = os.path.join(GEN, 'regex_classes.inc')
    with open(cpath, 'w', encoding='utf-8', newline='\n') as f:
        f.write('// GENERATED by native/tools/gen_tables.py. Do not edit.\n'
                '// \\s of Python re (str.isspace) and of regex V0 (White_Space).\n')
        f.write('static const char kPySpaceClass[] = "%s";\n'
                % class_text(py_space).replace('\\', '\\\\'))
        f.write('static const char kRxSpaceClass[] = "%s";\n'
                % class_text(rx_space).replace('\\', '\\\\'))
    print('%s: %d runs, lower %d, upper %d, title %d, strip %d'
          % (path, len(runs), len(lower), len(upper), len(title), len(strip)))


# --------------------------------------------------------------------------
# EstNLTK compound-token rules
# --------------------------------------------------------------------------
# Every 'normalized' lambda in patterns.py is one of these; each becomes a list
# of (pattern, replacement) substitutions (regex module, V0) applied to a group.
_LAMBDAS = {
    r"None": None,
    r"WHITESPACEPAT.sub('', m.group(0))": (0, [(r'\s', '')]),
    r"WHITESPACEPAT.sub('', m.group(1))": (1, [(r'\s', '')]),
    r"WHITESPACEPAT.sub('', m.group(2))": (2, [(r'\s', '')]),
    r"re.sub('\\s{2,}', ' ', m.group(0))": (0, [(r'\s{2,}', ' ')]),
    r"re.sub('[\\s\\.]', '', m.group(0))": (0, [(r'[\s\.]', '')]),
    r"re.sub('\\.\\s', '.', re.sub('\\s\\.', '.', m.group(1)))":
        (1, [(r'\s\.', '.'), (r'\.\s', '.')]),
    r"re.sub('\x01.\x02. \x03', '', m.group(0))": (0, [('\x01.\x02. \x03', '')]),
    r"re.sub('\x01. \x02', '', m.group(0))": (0, [('\x01. \x02', '')]),
}


def lambda_key(fn):
    # Decompile the lambda body through ast so formatting doesn't matter.
    import ast
    src = inspect.getsource(fn)
    i = src.index('lambda m:')
    body = src[i:]
    # Find the shortest prefix that parses as an expression.
    for end in range(len('lambda m:') + 1, len(body) + 1):
        try:
            node = ast.parse(body[:end].strip(), mode='eval')
        except SyntaxError:
            continue
        if isinstance(node.body, ast.Lambda):
            cand = ast.unparse(node.body.body)
            rest = body[end:].lstrip()
            if not rest or rest[0] in ',}\n#':
                return cand
    raise ValueError('cannot parse lambda: %r' % src)


def cstr(s):
    out = []
    for ch in s:
        o = ord(ch)
        if ch == '\\':
            out.append('\\\\')
        elif ch == '"':
            out.append('\\"')
        elif o < 0x20 or o == 0x7F:
            out.append('\\x%02x""' % o)
        else:
            out.append(ch)
    return 'u8"' + ''.join(out) + '"'


def flags_of(p):
    allowed = regex.X | regex.V0 | regex.U
    if p.flags & ~allowed:
        sys.exit('unexpected regex flags %x in %r' % (p.flags, p.pattern))
    return 1 if p.flags & regex.X else 0


# CompoundTokenTagger.__init__ defaults: every pattern group is on except
# tag_hashtags_and_usernames=False. Mirror its allow logic so the C++ port
# only ever sees the rules the default tagger uses.
_DISABLED_BY_DEFAULT = {'hashtag', 'username_mention'}


def enabled(p):
    return p['pattern_type'].lower() not in _DISABLED_BY_DEFAULT


def write_rules():
    tagger = ctt.CompoundTokenTagger()
    assert not tagger.tag_hashtags_and_usernames and all(
        getattr(tagger, a) for a in ('tag_numbers', 'tag_units', 'tag_email_and_www',
                                     'tag_emoticons', 'tag_xml', 'tag_initials',
                                     'tag_abbreviations', 'tag_case_endings',
                                     'tag_hyphenations')), 'tagger defaults changed'
    n_rules = len(tagger._tokenization_hints_tagger_1.ruleset.static_rules)
    assert n_rules == sum(enabled(p) for p in ctt.ALL_1ST_LEVEL_PATTERNS), n_rules
    path = os.path.join(GEN, 'estnltk_rules.inc')
    seen = set()
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write('// GENERATED by native/tools/gen_tables.py from EstNLTK %s '
                '(estnltk/taggers/standard/text_segmentation/patterns.py).\n'
                '// Do not edit.\n\n' % estnltk.__version__)
        for level, pats in ((1, ctt.ALL_1ST_LEVEL_PATTERNS), (2, ctt.ALL_2ND_LEVEL_PATTERNS)):
            f.write('static const CompoundRule kLevel%dRules[] = {\n' % level)
            for p in pats:
                if not enabled(p):
                    continue
                rx = p['_regex_pattern_']
                key = lambda_key(p['normalized'])
                if key not in _LAMBDAS:
                    sys.exit('unknown normalized lambda: %r' % key)
                seen.add(key)
                norm = _LAMBDAS[key]
                if norm is None:
                    ngroup, subs = -1, []
                else:
                    ngroup, subs = norm
                prio = ', '.join(str(x) for x in p['_priority_'])
                subs_txt = ', '.join('{%s, %s}' % (cstr(a), cstr(b)) for a, b in subs)
                left = p.get('left_strict', True)
                right = p.get('right_strict', True)
                f.write('  {%s, %d, %d, {%s}, %s, %d, {%s}, %s, %s},\n' % (
                    cstr(rx.pattern), flags_of(rx), p['_group_'], prio,
                    cstr(p['pattern_type']), ngroup, subs_txt,
                    'true' if left else 'false', 'true' if right else 'false'))
            f.write('};\n\n')
    print('%s: %d + %d rules' % (path,
                                 sum(enabled(p) for p in ctt.ALL_1ST_LEVEL_PATTERNS),
                                 sum(enabled(p) for p in ctt.ALL_2ND_LEVEL_PATTERNS)))


# --------------------------------------------------------------------------
# Data tables
# --------------------------------------------------------------------------
DELIM = 'NKDATA'


def raw_literal(name, text):
    assert ')' + DELIM + '"' not in text
    # Split into ~32 KB chunks: keeps compilers and editors happy.
    chunks, cur, size = [], [], 0
    for line in text.splitlines(keepends=True):
        cur.append(line)
        size += len(line.encode('utf-8'))
        if size > 32000:
            chunks.append(''.join(cur))
            cur, size = [], 0
    if cur:
        chunks.append(''.join(cur))
    body = '\n'.join('u8R"%s(%s)%s"' % (DELIM, c, DELIM) for c in chunks)
    return 'static const char %s[] =\n%s;\n\n' % (name, body)


def write_data():
    tts_dir = os.path.dirname(tts_preprocess_et.__file__)
    with open(os.path.join(tts_dir, 'data', 'names.txt'), encoding='utf-8') as f:
        names = f.read()
    for line in names.split('\n'):
        if line:
            assert line.count('\t') == 1, line
    reorder_file = var.DEFAULT_REORDERING_DICT
    postag_file = var.DEFAULT_POSTAG_FREQ_DICT
    with open(reorder_file, encoding='utf-8') as f:
        reorder = f.read()
    with open(postag_file, encoding='utf-8') as f:
        postag = f.read()
    # Check the reorderer's view of the file matches what the C++ parser does:
    # tab-separated, header text,lemma,ending,clitic,partofspeech,form,prob,freq.
    r = var.MorphAnalysisReorderer()
    assert r._word_to_ordering_header == ['text', 'lemma', 'ending', 'clitic',
                                          'partofspeech', 'form', 'prob', 'freq'], \
        r._word_to_ordering_header
    rows = list(csv.reader(reorder.splitlines(), dialect='excel-tab'))
    for row in rows:
        assert all('"' not in v and '\t' not in v for v in row), row
    # Number analysis rules, as the tagger loads them (pickle cache if present).
    rules = pat.PostMorphAnalysisTagger.load_number_analysis_rules(
        pat.DEFAULT_NUMBER_ANALYSIS_RULES)
    lines = []
    for number_re, by_suffix in rules.items():
        for suffix, analyses in by_suffix.items():
            for a in analyses:
                vals = (number_re, suffix, a['partofspeech'], a['form'], a['ending'])
                assert all('\t' not in v and '\n' not in v for v in vals)
                lines.append('\t'.join(vals))
    numrules = '\n'.join(lines) + '\n'
    path = os.path.join(GEN, 'data.inc')
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write('// GENERATED by native/tools/gen_tables.py. Do not edit.\n'
                '// kNames: tts_preprocess_et %s data/names.txt (MIT).\n'
                '// kReorderings, kPostagFreq: EstNLTK %s morph_analysis/reorderings/ '
                '(Apache-2.0).\n'
                '// kNumberRules: EstNLTK number_fixes/number_analysis_rules '
                '(number_re, suffix, pos, form, ending), in load order.\n\n'
                % (getattr(tts_preprocess_et, '__version__', '1.1.0'), estnltk.__version__))
        f.write(raw_literal('kNames', names))
        f.write(raw_literal('kReorderings', reorder))
        f.write(raw_literal('kPostagFreq', postag))
        f.write(raw_literal('kNumberRules', numrules))
    print('%s: names %d B, reorderings %d B, postag %d B, number rules %d lines'
          % (path, len(names.encode()), len(reorder.encode()), len(postag.encode()), len(lines)))


def main():
    os.makedirs(GEN, exist_ok=True)
    write_unicode()
    write_rules()
    write_data()


if __name__ == '__main__':
    main()
