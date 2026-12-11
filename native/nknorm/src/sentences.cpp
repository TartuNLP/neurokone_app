// Port of EstNLTK 1.7.4's SentenceTokenizer with its default settings, and
// of the part of NLTK 3.9's Punkt it runs on:
//   PunktTokenizer('estonian').sentences_from_tokens(<words layer texts>)
// followed by EstNLTK's corrections (SentenceTokenizer._make_layer):
//   A  no sentence end inside a compound token or after a non-ending
//      abbreviation ("Dr.", "prof.", "jne.")
//   B  prolonged ending punctuation ("?!", "...", "…") before a titlecased word
//   C  emoticons before a titlecased word
//   D  sentences from the ends
//   E  "\n\n" (paragraph end) always ends a sentence
//   F  regex merge rules for mistaken splits (dates, ranges, initials,
//      parentheses, quotes), some of which move the end instead
// (G, counting quotes, is off by default.)
//
// tools/gen_tables.py embeds the Punkt parameters and the merge rules
// (gen/sentence_rules.inc) and fails if any ported function changes upstream.
//
// EstNLTK: Apache-2.0 (dual GPL-2.0 OR Apache-2.0); NLTK and its punkt_tab
// models: Apache-2.0. See native/NOTICE.
#include <algorithm>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "estnltk.h"
#include "pyre.h"

namespace nk {
namespace est {
namespace {

using re::Dialect;
using re::Match;
using re::Regex;

struct MergeRule {
  const char *begin;  // matched against the previous sentence
  bool begin_dotall;
  const char *end;  // matched against this sentence
  bool end_dotall;
  bool shift_end;
  int begin_end_group;  // the (?P<end>...) group, -1 if none
  int end_end_group;
  const char *fix_type;
};

#include "gen/sentence_rules.inc"

// ---------------------------------------------------------------------------
// Tables
// ---------------------------------------------------------------------------

// re.compile(pattern, re.DOTALL if dotall else 0), compiled once. Everything
// here runs on nknorm's worker thread.
const Regex &PyRe(const char *pattern, bool dotall = false) {
  struct Entry {
    const char *pattern;
    bool dotall;
    std::unique_ptr<Regex> re;
  };
  static std::vector<Entry> cache;
  for (const Entry &e : cache)
    if (e.pattern == pattern && e.dotall == dotall) return *e.re;
  const std::string p = dotall ? std::string("(?s)") + pattern : std::string(pattern);
  cache.push_back({pattern, dotall, std::make_unique<Regex>(p, Dialect::kPython)});
  return *cache.back().re;
}

template <size_t N>
std::set<U32> StringSet(const char *const (&items)[N]) {
  std::set<U32> out;
  for (const char *s : items) out.insert(FromUtf8(s));
  return out;
}

const std::set<U32> &AbbrevTypes() {
  static const std::set<U32> s = StringSet(kAbbrevTypes);
  return s;
}

const std::set<U32> &SentStarters() {
  static const std::set<U32> s = StringSet(kSentStarters);
  return s;
}

const std::set<std::pair<U32, U32>> &Collocations() {
  static const std::set<std::pair<U32, U32>> s = [] {
    std::set<std::pair<U32, U32>> out;
    for (const auto &c : kCollocations) out.insert({FromUtf8(c[0]), FromUtf8(c[1])});
    return out;
  }();
  return s;
}

// params.ortho_context[typ], reduced to the bits Punkt reads.
struct Ortho {
  bool lc = false, mid_uc = false, uc = false, beg_lc = false;
};

// Looks typ up in kOrthoContext: binary search for the last block whose
// first type is <= typ, then a walk through that block. Blocks are lines;
// string_view compares bytes unsigned, like the generator's bytes sort.
Ortho OrthoContext(const U32 &typ) {
  const std::string key = ToUtf8(typ);
  const std::string_view blob(kOrthoContext, sizeof(kOrthoContext) - 1);
  auto head = [&](size_t block) { return blob.substr(block, blob.find('\t', block) - block); };
  size_t lo = 0, hi = blob.size(), found = std::string_view::npos;  // block starts
  while (lo < hi) {
    size_t block = lo + (hi - lo) / 2;
    while (block > lo && blob[block - 1] != '\n') --block;
    if (head(block) <= std::string_view(key)) {
      found = block;
      lo = blob.find('\n', block) + 1;
    } else {
      hi = block;
    }
  }
  if (found == std::string_view::npos) return {};
  const size_t eol = blob.find('\n', found);
  std::string cur;
  for (size_t i = found; i < eol;) {
    size_t tail = i;
    if (i != found) {
      cur.resize(static_cast<unsigned char>(blob[i]) - '!');  // shared prefix
      tail = i + 1;
    }
    const size_t tab = blob.find('\t', tail);
    cur.append(blob.data() + tail, tab - tail);
    if (cur == key) {
      const int v = blob[tab + 1] - '0';
      Ortho o;
      o.lc = true;
      o.mid_uc = (v & 1) != 0;
      o.uc = (v & 2) != 0;
      o.beg_lc = (v & 4) != 0;
      return o;
    }
    if (std::string_view(cur) > std::string_view(key)) break;  // sorted
    i = tab + 2;
  }
  return {};
}

// ---------------------------------------------------------------------------
// Punkt (nltk.tokenize.punkt)
// ---------------------------------------------------------------------------

struct PunktToken {
  U32 tok;
  U32 type;
  bool period_final = false;
  bool sentbreak = false;
  bool abbr = false;
  bool ellipsis = false;
};

PunktToken MakeToken(const U32 &tok) {
  PunktToken t;
  t.tok = tok;
  t.type = PyRe(kNumericRe).Sub(py::Lower(tok), U"##number##");
  t.period_final = py::EndsWith(tok, U".");
  return t;
}

U32 TypeNoPeriod(const PunktToken &t) {
  if (t.type.size() > 1 && t.type.back() == U'.') return py::Slice(t.type, 0, -1);
  return t.type;
}

U32 TypeNoSentPeriod(const PunktToken &t) {
  return t.sentbreak ? TypeNoPeriod(t) : t.type;
}

bool FirstUpper(const PunktToken &t) { return py::IsUpper(py::At(t.tok, 0)); }
bool FirstLower(const PunktToken &t) { return py::IsLower(py::At(t.tok, 0)); }

// _RE_INITIAL = [^\W\d]\.$ with re.match: one word character that is not a
// decimal digit, a period, then the end (or a final newline). Hand-ported:
// the translator doesn't take \W inside a class.
bool IsInitial(const U32 &tok) {
  if (tok.size() != 2 && !(tok.size() == 3 && tok[2] == U'\n')) return false;
  const char32_t c = tok[0];
  const bool word = py::IsAlpha(c) || py::IsDecimal(c) || py::IsDigit(c) ||
                    py::IsNumeric(c) || c == U'_';
  return word && !py::IsDecimal(c) && tok[1] == U'.';
}

// PunktBaseClass._first_pass_annotation
void FirstPass(PunktToken &t) {
  const U32 &tok = t.tok;
  if (tok == U"." || tok == U"?" || tok == U"!") {
    t.sentbreak = true;
  } else if (PyRe(kEllipsisRe).MatchAt(tok)) {
    t.ellipsis = true;
  } else if (t.period_final && !py::EndsWith(tok, U"..")) {
    const U32 head = py::Lower(py::Slice(tok, 0, -1));
    if (AbbrevTypes().count(head) || AbbrevTypes().count(py::Split(head, U"-").back()))
      t.abbr = true;
    else
      t.sentbreak = true;
  }
}

enum class Tri { kFalse, kTrue, kUnknown };

// PunktSentenceTokenizer._ortho_heuristic
Tri OrthoHeuristic(const PunktToken &t) {
  static const U32 kPunctuation = U";:,.!?";  // PUNCTUATION, single characters
  if (t.tok.size() == 1 && kPunctuation.find(t.tok[0]) != U32::npos) return Tri::kFalse;
  const Ortho oc = OrthoContext(TypeNoSentPeriod(t));
  if (FirstUpper(t) && oc.lc && !oc.mid_uc) return Tri::kTrue;
  if (FirstLower(t) && (oc.uc || !oc.beg_lc)) return Tri::kFalse;
  return Tri::kUnknown;
}

// PunktSentenceTokenizer._second_pass_annotation (updates t1 only)
void SecondPass(PunktToken &t1, const PunktToken &t2) {
  if (!t1.period_final) return;
  const U32 typ = TypeNoPeriod(t1);
  const U32 next_typ = TypeNoSentPeriod(t2);
  const bool initial = IsInitial(t1.tok);
  if (Collocations().count({typ, next_typ})) {
    t1.sentbreak = false;
    t1.abbr = true;
    return;
  }
  if ((t1.abbr || t1.ellipsis) && !initial) {
    if (OrthoHeuristic(t2) == Tri::kTrue) {
      t1.sentbreak = true;
      return;
    }
    if (FirstUpper(t2) && SentStarters().count(next_typ)) {
      t1.sentbreak = true;
      return;
    }
  }
  if (initial || typ == U"##number##") {
    const Tri starter = OrthoHeuristic(t2);
    if (starter == Tri::kFalse) {
      t1.sentbreak = false;
      t1.abbr = true;
      return;
    }
    if (starter == Tri::kUnknown && initial && FirstUpper(t2) &&
        !OrthoContext(next_typ).lc) {
      t1.sentbreak = false;
      t1.abbr = true;
    }
  }
}

// ---------------------------------------------------------------------------
// SentenceTokenizer (estnltk/taggers/standard/text_segmentation)
// ---------------------------------------------------------------------------

using WordIds = std::vector<size_t>;  // a sentence: indices into the words

bool HasType(const CompoundToken &c, const char *t) {
  return std::find(c.type.begin(), c.type.end(), t) != c.type.end();
}

U32 LStripSpace(const U32 &s) {
  size_t i = 0;
  while (i < s.size() && py::IsSpace(s[i])) ++i;
  return s.substr(i);
}

U32 RStripSpace(const U32 &s) {
  size_t n = s.size();
  while (n > 0 && py::IsSpace(s[n - 1])) --n;
  return s.substr(0, n);
}

struct Ctx {
  const U32 &raw;
  const std::vector<Word> &words;
  long Start(size_t w) const { return words[w].span.start; }
  long End(size_t w) const { return words[w].span.end; }
  // raw_text[sent[0].start:sent[-1].end]
  U32 Text(const WordIds &s) const {
    return py::Slice(raw, Start(s.front()), End(s.back()));
  }
};

// _split_by_double_newlines
std::vector<WordIds> SplitByDoubleNewlines(const Ctx &c,
                                           const std::vector<WordIds> &sents) {
  std::vector<WordIds> out;
  for (const WordIds &s : sents) {
    if (!py::Contains(c.Text(s), U"\n\n")) {
      out.push_back(s);
      continue;
    }
    WordIds cur;
    for (size_t k = 0; k < s.size(); ++k) {
      cur.push_back(s[k]);
      if (k + 1 < s.size() &&
          py::Contains(py::Slice(c.raw, c.End(s[k]), c.Start(s[k + 1])), U"\n\n")) {
        out.push_back(std::move(cur));
        cur.clear();
      }
    }
    if (!cur.empty()) out.push_back(std::move(cur));
  }
  return out;
}

// _find_new_sentence_ending: the (start, end) of the <end> group if its end
// is a word end of that sentence.
std::optional<std::pair<long, long>> FindNewEnding(const Ctx &c, const MergeRule &rule,
                                                   const WordIds &this_sent,
                                                   const WordIds &prev_sent) {
  if (!rule.shift_end) return std::nullopt;
  auto attempt = [&](const char *pattern, bool dotall, int group,
                     const WordIds &sent) -> std::optional<std::pair<long, long>> {
    if (group < 0) return std::nullopt;
    Match m;
    if (!PyRe(pattern, dotall).MatchAt(LStripSpace(c.Text(sent)), &m) || !m.Matched(group))
      return std::nullopt;
    const long start = c.Start(sent.front()) + m.Start(group);
    const long end = c.Start(sent.front()) + m.End(group);
    bool word_end = false;
    for (size_t w : sent) {
      if (c.End(w) == end) word_end = true;
      if (c.End(w) > end) break;
    }
    if (word_end) return std::make_pair(start, end);
    return std::nullopt;
  };
  if (auto r = attempt(rule.end, rule.end_dotall, rule.end_end_group, this_sent)) return r;
  return attempt(rule.begin, rule.begin_dotall, rule.begin_end_group, prev_sent);
}

// _perform_merge_split: join both, split again at `end`.
std::optional<std::pair<WordIds, WordIds>> MergeSplit(const Ctx &c, long end,
                                                      const WordIds &this_sent,
                                                      const WordIds &prev_sent) {
  WordIds first, second;
  for (const WordIds *s : {&prev_sent, &this_sent})
    for (size_t w : *s) {
      if (c.End(w) <= end)
        first.push_back(w);
      else if (c.Start(w) >= end)
        second.push_back(w);
    }
  if (first.size() + second.size() != prev_sent.size() + this_sent.size()) return std::nullopt;
  if (first.empty() || second.empty()) return std::nullopt;
  return std::make_pair(std::move(first), std::move(second));
}

// _merge_mistakenly_split_sentences
std::vector<WordIds> MergeMistakenlySplit(const Ctx &c, const std::vector<WordIds> &sents) {
  std::vector<WordIds> out;
  for (size_t sid = 0; sid < sents.size(); ++sid) {
    const WordIds &cur = sents[sid];
    bool merge = false;
    std::optional<std::pair<long, long>> shift;
    if (sid > 0) {
      const WordIds &last = out.back();
      if (!py::Contains(py::Slice(c.raw, c.End(last.back()), c.Start(cur.front())), U"\n\n")) {
        const U32 this_text = LStripSpace(c.Text(cur));
        const U32 prev_text = RStripSpace(c.Text(last));
        for (const MergeRule &rule : kMergeRules) {
          if (PyRe(rule.end, rule.end_dotall).MatchAt(this_text) &&
              PyRe(rule.begin, rule.begin_dotall).MatchAt(prev_text)) {
            merge = true;
            if (rule.shift_end) shift = FindNewEnding(c, rule, cur, last);
            break;
          }
        }
      }
    }
    if (!merge) {
      out.push_back(cur);
    } else if (shift) {
      // Merge, then split again at the shifted end; if that would be
      // ill-formed, keep the sentences as they were.
      auto split = MergeSplit(c, shift->second, cur, out.back());
      if (split) {
        out.back() = std::move(split->first);
        out.push_back(std::move(split->second));
      } else {
        out.push_back(cur);
      }
    } else {
      out.back().insert(out.back().end(), cur.begin(), cur.end());
    }
  }
  return out;
}

}  // namespace

std::vector<Span> Sentences(const U32 &text, MorphSession &morph) {
  const Text seg = Segment(text, morph);
  const std::vector<Word> &words = seg.words;
  const size_t n = words.size();
  const Ctx c{text, words};

  // Punkt over the word texts: first pass, then pairs (tok, next) in order,
  // each pair reading the next token's first-pass annotation.
  std::vector<PunktToken> toks;
  toks.reserve(n);
  for (const Word &w : words) {
    toks.push_back(MakeToken(w.text));
    FirstPass(toks.back());
  }
  for (size_t i = 0; i + 1 < n; ++i) SecondPass(toks[i], toks[i + 1]);
  std::set<long> ends;
  for (size_t i = 0; i < n; ++i)
    if (toks[i].sentbreak) ends.insert(words[i].span.end);
  if (n > 0) ends.insert(words.back().span.end);  // Punkt's last sentence

  // A) no ends after non-ending abbreviations or inside compound tokens
  for (const CompoundToken &ct : seg.compound_tokens) {
    const size_t keep = HasType(ct, "non_ending_abbreviation") ? 0 : 1;
    for (size_t k = 0; k + keep < ct.base.size(); ++k) ends.erase(ct.base[k].end);
  }

  // B) prolonged ending punctuation before a titlecased word
  {
    std::vector<U32> run;
    for (size_t wid = 0; wid < n; ++wid) {
      const Word &word = words[wid];
      if (PyRe(kEndingPunctRe).MatchAt(word.text))
        run.push_back(word.text);
      else
        run.clear();
      if (!(run.size() > 1 || (run.size() == 1 && (run[0] == U"…" || run[0].size() > 1))))
        continue;
      if (wid + 1 >= n) continue;
      const U32 &next = words[wid + 1].text;
      if (next.size() > 1 && py::IsUpper(next[0]) &&
          (py::IsLower(next[1]) || py::IsUpper(U32View(next)))) {
        ends.insert(word.span.end);
        if (wid >= run.size()) {
          const U32 &prev = words[wid - run.size()].text;
          if (prev == U"[" || prev == U"(" || prev == U"\"") ends.erase(word.span.end);
        }
      }
    }
  }

  // C) emoticons before a titlecased word
  {
    std::set<long> emoticons;  // start positions
    for (const CompoundToken &ct : seg.compound_tokens)
      if (HasType(ct, "emoticon")) emoticons.insert(ct.start());
    size_t run = 0;
    for (size_t wid = 0; wid < n; ++wid) {
      if (emoticons.count(words[wid].span.start))
        ++run;
      else
        run = 0;
      if (run == 0 || wid + 1 >= n) continue;
      const Word &next = words[wid + 1];
      if (!emoticons.count(next.span.start) && next.text.size() > 1 &&
          py::IsUpper(next.text[0]) && py::IsLower(next.text[1])) {
        ends.insert(words[wid].span.end);
        if (wid >= run) ends.erase(words[wid - run].span.end);
      }
    }
  }

  // D) sentences from the ends
  if (n > 0) ends.insert(words.back().span.end);
  std::vector<WordIds> sents;
  WordIds cur;
  for (size_t i = 0; i < n; ++i) {
    cur.push_back(i);
    if (ends.count(words[i].span.end)) {
      sents.push_back(std::move(cur));
      cur.clear();
    }
  }

  // E) paragraph ends, F) merge rules
  sents = SplitByDoubleNewlines(c, sents);
  sents = MergeMistakenlySplit(c, sents);

  std::vector<Span> out;
  for (const WordIds &s : sents) out.push_back({c.Start(s.front()), c.End(s.back())});
  return out;
}

}  // namespace est
}  // namespace nk
