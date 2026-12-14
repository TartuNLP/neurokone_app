// Port of EstNLTK 1.7.4 segmentation + morphology wrappers; see estnltk.h.
// Function names point at the Python they port. Python quirks are kept on
// purpose (and marked "quirk") because the TTS models were trained on the
// output of the Python code, warts included.
#include "estnltk.h"

#include <algorithm>
#include <array>
#include <cstdlib>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <unordered_map>
#include <utility>

#include "data.h"
#include "pyre.h"

namespace nk {
namespace est {
namespace {

using re::Dialect;
using re::Match;
using re::Regex;

struct CompoundRule {
  const char *pattern;
  int verbose;
  int group;
  std::vector<int> priority;
  const char *pattern_type;
  int norm_group;  // -1: normalized is None
  std::vector<std::pair<const char *, const char *>> subs;
  bool left_strict;
  bool right_strict;
};

#include "gen/estnltk_rules.inc"

const U32 kNewPara = U"\n\n";  // CompoundTokenTagger do_not_join_on_strings

// ---------------------------------------------------------------------------
// Compiled rule sets
// ---------------------------------------------------------------------------
struct CompiledRule {
  const CompoundRule *def;
  std::unique_ptr<Regex> re;
  std::vector<std::pair<std::unique_ptr<Regex>, U32>> subs;
};

std::vector<CompiledRule> CompileRules(const CompoundRule *rules, size_t n) {
  std::vector<CompiledRule> out;
  for (size_t i = 0; i < n; ++i) {
    CompiledRule c;
    c.def = &rules[i];
    c.re.reset(new Regex(std::string(rules[i].pattern), Dialect::kRegexV0,
                         rules[i].verbose ? re::kVerbose : re::kNoFlags));
    for (const auto &s : rules[i].subs)
      c.subs.emplace_back(new Regex(std::string(s.first), Dialect::kRegexV0),
                          FromUtf8(s.second));
    out.push_back(std::move(c));
  }
  return out;
}

const std::vector<CompiledRule> &Level1() {
  static const std::vector<CompiledRule> r =
      CompileRules(kLevel1Rules, sizeof(kLevel1Rules) / sizeof(kLevel1Rules[0]));
  return r;
}

const std::vector<CompiledRule> &Level2() {
  static const std::vector<CompiledRule> r =
      CompileRules(kLevel2Rules, sizeof(kLevel2Rules) / sizeof(kLevel2Rules[0]));
  return r;
}

const Regex &R(const char *pattern, Dialect d) {
  // Small cache of fixed patterns, compiled once.
  static std::mutex mu;
  static std::map<std::pair<std::string, int>, std::unique_ptr<Regex>> cache;
  std::lock_guard<std::mutex> lock(mu);
  auto key = std::make_pair(std::string(pattern), static_cast<int>(d));
  auto it = cache.find(key);
  if (it == cache.end())
    it = cache.emplace(key, std::unique_ptr<Regex>(new Regex(key.first, d))).first;
  return *it->second;
}

const Regex &Rx(const char *pattern) { return R(pattern, Dialect::kRegexV0); }
const Regex &Py(const char *pattern) { return R(pattern, Dialect::kPython); }

// patterns.MACROS['LETTERS'] etc.
#define NK_LETTERS "a-zšžõäöüA-ZŠŽÕÄÖÜ"

// ---------------------------------------------------------------------------
// resolve_conflicts (estnltk_core/layer_operations/conflict_resolver.py)
// ---------------------------------------------------------------------------
// spans: in layer order. Returns which spans get deleted.
template <class Key>
std::vector<bool> ResolveConflicts(const std::vector<Span> &spans,
                                   const std::vector<Key> &keys,
                                   bool keep_equal) {
  const size_t n = spans.size();
  std::vector<std::set<size_t>> conf(n);
  std::vector<bool> in_map(n, false);
  std::vector<size_t> order;  // dict insertion order
  auto touch = [&](size_t a) {
    if (!in_map[a]) {
      in_map[a] = true;
      order.push_back(a);
    }
  };
  // iterate_intersecting_spans()
  for (size_t i = 0; i < n; ++i) {
    for (size_t j = i + 1; j < n; ++j) {
      if (spans[i].start <= spans[j].start && spans[j].start < spans[i].end) {
        touch(i);
        touch(j);
        conf[i].insert(j);
        conf[j].insert(i);
      } else if (spans[i].end < spans[j].start) {
        break;
      }
    }
  }
  std::stable_sort(order.begin(), order.end(),
                   [&](size_t a, size_t b) { return keys[a] < keys[b]; });
  std::vector<bool> deleted(n, false);
  for (size_t bs : order) {
    if (!in_map[bs]) continue;
    std::vector<size_t> del;
    for (size_t c : conf[bs])
      if (!keep_equal || keys[bs] < keys[c]) del.push_back(c);
    for (size_t c : del) {
      std::vector<size_t> ccs(conf[c].begin(), conf[c].end());
      for (size_t cc : ccs) {
        if (!in_map[cc]) throw PyError("KeyError in resolve_conflicts");
        if (conf[cc].size() == 1) {
          in_map[cc] = false;
          conf[cc].clear();
        } else {
          conf[cc].erase(c);
        }
      }
      in_map[c] = false;
      conf[c].clear();
      deleted[c] = true;
    }
  }
  return deleted;
}

// ---------------------------------------------------------------------------
// RegexTagger(KEEP_ALL, overlapped=False) + resolve_conflicts(priority)
// ---------------------------------------------------------------------------
struct HintAnno {
  const CompoundRule *rule;
  std::optional<U32> normalized;
  bool operator==(const HintAnno &o) const {
    return normalized == o.normalized && rule->priority == o.rule->priority &&
           std::string(rule->pattern_type) == o.rule->pattern_type &&
           rule->left_strict == o.rule->left_strict &&
           rule->right_strict == o.rule->right_strict;
  }
};

struct HintSpan {
  Span span;
  std::vector<HintAnno> annos;
};

std::optional<U32> Normalize(const CompiledRule &rule, const Match &m) {
  if (rule.def->norm_group < 0) return std::nullopt;
  if (!m.Matched(rule.def->norm_group))
    throw PyError("TypeError: normalized lambda got None");
  U32 s = m.Group(rule.def->norm_group);
  for (const auto &sub : rule.subs) s = sub.first->Sub(s, sub.second);
  return s;
}

std::vector<HintSpan> Hints(const U32 &text,
                            const std::vector<CompiledRule> &rules) {
  struct Tuple {
    Span span;
    size_t rule;
    std::optional<U32> normalized;
  };
  std::vector<Tuple> tuples;
  for (size_t r = 0; r < rules.size(); ++r) {
    const int g = rules[r].def->group;
    for (const Match &m : rules[r].re->FindIter(text)) {
      if (!m.Matched(g) || m.Start(g) == m.End(g)) continue;
      tuples.push_back({{m.Start(g), m.End(g)}, r, Normalize(rules[r], m)});
    }
  }
  std::stable_sort(tuples.begin(), tuples.end(),
                   [](const Tuple &a, const Tuple &b) { return a.span < b.span; });
  std::vector<HintSpan> layer;
  for (Tuple &t : tuples) {
    if (layer.empty() || !(layer.back().span == t.span))
      layer.push_back({t.span, {}});
    HintAnno a{rules[t.rule].def, std::move(t.normalized)};
    auto &annos = layer.back().annos;
    if (std::find(annos.begin(), annos.end(), a) == annos.end())
      annos.push_back(std::move(a));
  }
  // _resolve_ambiguous_span: keep the minimal priorities (ties kept)
  for (HintSpan &hs : layer) {
    std::vector<HintAnno> result;
    for (HintAnno &a : hs.annos) {
      if (result.empty() || a.rule->priority < result.back().rule->priority)
        result = {a};
      else if (a.rule->priority == result.back().rule->priority)
        result.push_back(a);
    }
    hs.annos = std::move(result);
  }
  std::vector<Span> spans;
  std::vector<std::vector<int>> keys;
  for (const HintSpan &hs : layer) {
    spans.push_back(hs.span);
    keys.push_back(hs.annos[0].rule->priority);
  }
  std::vector<bool> del = ResolveConflicts(spans, keys, /*keep_equal=*/true);
  std::vector<HintSpan> out;
  for (size_t i = 0; i < layer.size(); ++i)
    if (!del[i]) out.push_back(std::move(layer[i]));
  return out;
}

// ---------------------------------------------------------------------------
// MorphAnalyzedToken.normal (morph_analysis/proxy/morph_analyzed_token.py)
// ---------------------------------------------------------------------------
class HyphenNormalizer {
 public:
  explicit HyphenNormalizer(MorphSession &m) : morph_(m) {}

  // CompoundTokenTagger._normalize_word_with_hyphens(); ignore list is empty.
  std::optional<U32> Normalize(const U32 &word) {
    U32 n = Normal(word);
    if (n == word) return std::nullopt;
    return n;
  }

 private:
  const std::vector<Analysis> &Analyses(const U32 &w) {
    auto it = cache_.find(w);
    if (it != cache_.end()) return it->second;
    // Vabamorf.instance().analyze([w], guess=False, propername=False,
    //                             disambiguate=False)
    std::vector<WordAnalysis> r =
        morph_.Analyze({ToUtf8(w)}, false, false, false);
    std::vector<Analysis> a = r.empty() ? std::vector<Analysis>{} : r[0].analysis;
    return cache_.emplace(w, std::move(a)).first->second;
  }

  bool IsWord(const U32 &w) {
    for (const Analysis &a : Analyses(w))
      if (a.partofspeech != "Y" && a.partofspeech != "Z") return true;
    return false;
  }

  bool IsWordConservative(const U32 &w) {
    if (w.find('-') == U32::npos) return IsWord(w);
    static const std::set<U32> syllables = {
        U"ta", U"te", U"ma", U"va", U"de", U"me", U"ka", U"sa", U"su",
        U"mu", U"ju", U"era", U"eri", U"eks", U"all", U"esi", U"oma", U"ees"};
    std::vector<U32> parts = py::Split(w, U"-");
    if (syllables.count(parts[0])) return false;
    if (IsWord(w)) {
      for (const U32 &p : parts)
        if (!IsWord(p)) return false;
      return true;
    }
    return false;
  }

  static U32 RemoveStammer(const U32 &w, size_t max_len = 2) {
    if (w.find('-') == U32::npos) return w;
    std::vector<U32> parts = py::Split(w, U"-");
    bool removed = false;
    while (parts.size() > 1) {
      if (parts[0].size() > max_len) break;
      if (py::StartsWith(parts[1], parts[0])) {
        parts.erase(parts.begin());
        removed = true;
      } else {
        break;
      }
    }
    if (parts[0].size() < 3) return w;
    if (removed) return py::Join(parts, U"-");
    return w;
  }

  static U32 RemoveHyphensSmart(const U32 &w) {
    if (w.find('-') == U32::npos) return w;
    std::vector<U32> parts = py::Split(w, U"-");
    for (long i = static_cast<long>(parts.size()) - 1; i > 0; --i) {
      const U32 &a = parts[i - 1];
      const U32 &b = parts[i];
      if (!a.empty() && !b.empty() && a.back() == b.front()) {
        if ((a.size() > 1 && a[a.size() - 2] == a.back()) ||
            (b.size() > 1 && b[0] == b[1]))
          parts.insert(parts.begin() + i, U"-");
      }
    }
    return py::Join(parts, U"");
  }

  U32 Normal(const U32 &w) {
    if (w.find('-') == U32::npos) return w;
    if (!py::IsAlpha(py::Replace(w, U"-", U""))) return w;
    if (Rx("^([" NK_LETTERS "]+)-$").MatchAt(w)) return w;
    U32 r1 = RemoveStammer(py::Strip(w, U"-"));
    if (IsWordConservative(r1)) return r1;
    U32 r2 = RemoveHyphensSmart(r1);
    if (IsWordConservative(r2)) return r2;
    U32 r3 = py::Replace(r2, U"-", U"");
    if (IsWord(r3)) return r3;
    if (IsWordConservative(r1)) return r1;
    return w;
  }

  MorphSession &morph_;
  std::map<U32, std::vector<Analysis>> cache_;
};

// ---------------------------------------------------------------------------
// CompoundTokenTagger
// ---------------------------------------------------------------------------
struct CT {
  std::vector<Span> base;
  std::vector<std::string> type;
  std::optional<U32> normalized;
  long start() const { return base.front().start; }
  long end() const { return base.back().end; }
};

bool AnyStartsWith(const std::vector<HintAnno> &annos, const std::string &p) {
  for (const HintAnno &a : annos)
    if (std::string(a.rule->pattern_type).compare(0, p.size(), p) == 0)
      return true;
  return false;
}

// _get_covered_tokens()
template <class T, class GetSpan>
std::vector<size_t> Covered(long start, long end, bool ls, bool rs,
                            const std::vector<T> &spans, GetSpan get,
                            long *last_index, bool optimize) {
  std::vector<size_t> covered;
  if (spans.empty()) return covered;
  long id = 0;
  if (optimize && *last_index >= 0) id = *last_index;
  while (id < static_cast<long>(spans.size())) {
    const Span s = get(spans[id]);
    if (!ls && rs) {
      if (start <= s.end && s.end <= end) covered.push_back(id);
    } else if (ls && !rs) {
      if (start <= s.start && s.start <= end) covered.push_back(id);
    } else if (ls && rs) {
      if (start <= s.start && s.end <= end) covered.push_back(id);
    }
    if (optimize && end < s.start) {
      *last_index = id - 1;
      break;
    }
    ++id;
  }
  return covered;
}

// _insert_span()
template <class T, class GetSpan>
void InsertSpan(const T &item, std::vector<T> &list, GetSpan get,
                bool discard_duplicate) {
  const Span s = get(item);
  bool inserted = false, dup = false;
  for (size_t i = 0; i < list.size(); ++i) {
    const Span o = get(list[i]);
    if (s.start == o.start && s.end == o.end) dup = true;
    if (s.end <= o.start) {
      if (!discard_duplicate || !dup) {
        list.insert(list.begin() + i, item);
        inserted = true;
        break;
      }
    }
  }
  if (!inserted && (!discard_duplicate || !dup)) list.push_back(item);
}

Span CTSpan(const CT &c) { return {c.start(), c.end()}; }
Span SelfSpan(const Span &s) { return s; }

// _create_new_spanlist()
CT CreateNewSpanlist(const U32 &raw, const std::vector<CT> &cover_cts,
                     const std::vector<Span> &cover_toks, const HintSpan &join) {
  std::vector<Span> bases;
  for (const CT &c : cover_cts)
    for (const Span &b : c.base) InsertSpan(b, bases, SelfSpan, true);
  for (const Span &t : cover_toks) InsertSpan(t, bases, SelfSpan, true);

  std::map<long, std::pair<U32, long>> norms;
  std::vector<std::string> types;
  for (const CT &c : cover_cts) {
    if (c.normalized) norms[c.start()] = {*c.normalized, c.end()};
    for (const std::string &t : c.type) types.push_back(t);
  }
  types.push_back(join.annos[0].rule->pattern_type);
  // `joining_span.normalized` is a non-empty attribute list -> truthy
  if (!join.annos[0].normalized)
    throw PyError("TypeError: None normalization in 2nd level hint");
  norms[join.span.start] = {*join.annos[0].normalized, join.span.end};

  CT out;
  out.base = bases;
  const long start = bases.front().start, end = bases.back().end;
  if (!norms.empty()) {
    std::vector<U32> parts;
    long i = start;
    bool last_single = true;
    size_t guard = 0;
    while (i < end) {
      if (++guard > 1000000) throw PyError("normalization loop");
      auto prev = norms.find(i - 1);
      if (prev != norms.end() && !parts.empty() && !last_single) {
        U32 ch = py::Slice(raw, i - 1, i);
        if (py::EndsWith(parts.back(), ch) &&
            py::StartsWith(prev->second.first, ch)) {
          parts.push_back(py::SliceFrom(prev->second.first, 1));
          i = prev->second.second;
          last_single = false;
          continue;
        }
      }
      auto cur = norms.find(i);
      if (cur != norms.end()) {
        parts.push_back(cur->second.first);
        i = cur->second.second;
        last_single = false;
      } else {
        parts.push_back(py::Slice(raw, i, i + 1));
        last_single = true;
        ++i;
      }
    }
    out.normalized = py::Join(parts, U"");
  }
  // "repairs" on the types
  auto has = [&](const char *t) {
    return std::find(types.begin(), types.end(), t) != types.end();
  };
  auto remove_first = [&](const char *t) {
    types.erase(std::find(types.begin(), types.end(), t));
  };
  const U32 full = py::Slice(raw, start, end);
  if (has("non_ending_abbreviation") && has("case_ending") &&
      py::EndsWith(full, U"st"))
    remove_first("non_ending_abbreviation");
  if (has("sign") && has("hyphenation") && !full.empty() &&
      Rx("([" NK_LETTERS "]+)").MatchAt(U32(1, full[0])))
    remove_first("sign");
  out.type = types.empty() ? std::vector<std::string>{"tokenization_hint"} : types;
  return out;
}

template <class T, class GetSpan>
std::vector<T> RemoveOverlapped(const std::vector<CT> &compounds,
                                const std::vector<T> &regular, GetSpan get) {
  std::vector<T> out;
  for (const T &r : regular) {
    const Span s = get(r);
    bool inside = false;
    for (const CT &c : compounds)
      if (c.start() <= s.start && s.end <= c.end()) {
        inside = true;
        break;
      }
    if (!inside) out.push_back(r);
  }
  return out;
}

std::vector<CompoundToken> CompoundTokens(const U32 &text,
                                          const std::vector<Span> &tokens,
                                          MorphSession &morph) {
  struct HintEnd {
    long end;
    std::string type;
    std::optional<U32> normalized;
  };
  // 1) 1st level hints
  std::map<long, HintEnd> hints;
  for (const HintSpan &hs : Hints(text, Level1())) {
    if (AnyStartsWith(hs.annos, "negative:")) continue;
    if (hints.count(hs.span.start))
      throw PyError("Unexpected overlapping tokenization hints");
    if (py::Contains(py::Slice(text, hs.span.start, hs.span.end), kNewPara))
      continue;
    hints[hs.span.start] = {hs.span.end, hs.annos[0].rule->pattern_type,
                            hs.annos[0].normalized};
  }

  // 2) hints + hyphenation correction
  HyphenNormalizer hyphens(morph);
  std::vector<CT> cts;
  enum { kNone, kDash, kSecond, kEnd } status = kNone;
  long hyph_start = 0;
  bool have_last_end = false;
  long last_end = 0;
  const long ntok = static_cast<long>(tokens.size());
  for (long i = 0; i < ntok; ++i) {
    const Span &tok = tokens[i];
    auto h = hints.find(tok.start);
    if (h != hints.end()) {
      long end_idx = -1;
      for (long j = i; j < ntok; ++j) {
        if (tokens[j].end == h->second.end)
          end_idx = j;
        else if (h->second.end < tokens[j].start)
          break;
      }
      if (end_idx > 0) {  // quirk: `if end_token_index:` skips index 0
        CT c;
        c.base.assign(tokens.begin() + i, tokens.begin() + end_idx + 1);
        c.type = {h->second.type};
        c.normalized = h->second.normalized;
        cts.push_back(std::move(c));
      }
    }
    const bool adjacent = have_last_end && last_end == tok.start;
    const bool is_dash = py::Slice(text, tok.start, tok.end) == U"-";
    if (status == kNone) {
      if (adjacent && is_dash)
        status = kDash;
      else
        hyph_start = i;
    } else if (status == kDash) {
      status = adjacent ? kSecond : kEnd;
    } else if (status == kSecond) {
      status = (adjacent && is_dash) ? kDash : kEnd;
    }
    if (status == kEnd && hyph_start + 1 < i) {
      const long hs = tokens[hyph_start].start, he = tokens[i - 1].end;
      const U32 snippet = py::Slice(text, hs, he);
      if (Rx("([" NK_LETTERS "]+)").Search(snippet) ||
          Rx("^(-{2,})$").MatchAt(snippet)) {
        CT c;
        c.base.assign(tokens.begin() + hyph_start, tokens.begin() + i);
        c.type = {"hyphenation"};
        c.normalized = hyphens.Normalize(snippet);
        cts.push_back(std::move(c));
      }
      status = kNone;
      hyph_start = i;
    }
    last_end = tok.end;
    have_last_end = true;
  }

  // 3) 2nd level hints
  long last_sp_start = -1;
  long last_token_index = 0;
  for (const HintSpan &sp : Hints(text, Level2())) {
    if (!(last_sp_start < sp.span.start))
      throw PyError("AssertionError: 2nd level hints overlap");
    const bool ls = sp.annos[0].rule->left_strict;
    const bool rs = sp.annos[0].rule->right_strict;
    long unused = -1;
    std::vector<CT> cov_cts;
    for (size_t k : Covered(sp.span.start, sp.span.end, ls, rs, cts, CTSpan,
                            &unused, false))
      cov_cts.push_back(cts[k]);
    std::vector<Span> cov_toks;
    for (size_t k : Covered(sp.span.start, sp.span.end, ls, rs, tokens,
                            SelfSpan, &last_token_index, true))
      cov_toks.push_back(tokens[k]);
    cov_toks = RemoveOverlapped(cov_cts, cov_toks, SelfSpan);

    bool ok = true;
    const long tl = static_cast<long>(text.size());
    const long left = std::min(cov_toks.empty() ? tl : cov_toks.front().start,
                               cov_cts.empty() ? tl : cov_cts.front().start());
    if (ls && sp.span.start != left) ok = false;
    const long right = std::max(cov_toks.empty() ? -1L : cov_toks.back().end,
                                cov_cts.empty() ? -1L : cov_cts.back().end());
    if (rs && sp.span.end != right) ok = false;
    last_sp_start = sp.span.start;
    if ((!cov_cts.empty() || !cov_toks.empty()) && ok) {
      CT span = CreateNewSpanlist(text, cov_cts, cov_toks, sp);
      if (py::Contains(py::Slice(text, span.start(), span.end()), kNewPara))
        continue;
      cts = RemoveOverlapped(cov_cts, cts, CTSpan);
      InsertSpan(span, cts, CTSpan, false);
    }
  }

  // 4) layer: merge equal base spans, resolve conflicts (MAX, keep_equal
  //    False), then Disambiguator keeps each span's first annotation.
  struct LayerSpan {
    std::vector<Span> base;
    std::vector<CT> annos;
  };
  std::vector<LayerSpan> layer;
  for (CT &c : cts) {
    auto it = std::find_if(layer.begin(), layer.end(),
                           [&](const LayerSpan &l) { return l.base == c.base; });
    if (it == layer.end()) {
      layer.push_back({c.base, {c}});
    } else {
      bool dup = false;
      for (const CT &a : it->annos)
        if (a.type == c.type && a.normalized == c.normalized) dup = true;
      if (!dup) it->annos.push_back(c);
    }
  }
  auto base_less = [](const std::vector<Span> &a, const std::vector<Span> &b) {
    const Span sa{a.front().start, a.back().end}, sb{b.front().start, b.back().end};
    if (!(sa == sb)) return sa < sb;
    return std::lexicographical_compare(a.begin(), a.end(), b.begin(), b.end());
  };
  std::stable_sort(layer.begin(), layer.end(),
                   [&](const LayerSpan &a, const LayerSpan &b) {
                     return base_less(a.base, b.base);
                   });
  struct MaxKey {
    long neg_len;
    const std::vector<Span> *base;
    bool operator<(const MaxKey &o) const {
      if (neg_len != o.neg_len) return neg_len < o.neg_len;
      const Span sa{base->front().start, base->back().end};
      const Span sb{o.base->front().start, o.base->back().end};
      if (!(sa == sb)) return sa < sb;
      return std::lexicographical_compare(base->begin(), base->end(),
                                          o.base->begin(), o.base->end());
    }
  };
  std::vector<Span> spans;
  std::vector<MaxKey> keys;
  for (const LayerSpan &l : layer) {
    spans.push_back({l.base.front().start, l.base.back().end});
    keys.push_back({l.base.front().start - l.base.back().end, &l.base});
  }
  std::vector<bool> del = ResolveConflicts(spans, keys, /*keep_equal=*/false);
  std::vector<CompoundToken> out;
  for (size_t i = 0; i < layer.size(); ++i) {
    if (del[i]) continue;
    CompoundToken ct;
    ct.base = layer[i].base;
    ct.type = layer[i].annos[0].type;
    ct.normalized = layer[i].annos[0].normalized;
    out.push_back(std::move(ct));
  }
  return out;
}

// ---------------------------------------------------------------------------
// Morphology helpers
// ---------------------------------------------------------------------------
// morf.py get_group_tokens + get_lemma, on a root without phonetic markers.
U32 LemmaFromRoot(const U32 &root, const U32 &pos) {
  static const U32 markers = U"~?]<_+=";
  U32 lemma;
  if ((root.size() == 1 && markers.find(root[0]) != U32::npos) || root == U"-" ||
      root == U"_") {
    lemma = root;
  } else {
    bool first = true;
    for (const U32 &group : py::Split(root, U"-")) {
      if (!first) lemma.push_back('-');
      first = false;
      for (const U32 &tok : py::Split(group, U"_")) {
        // trim_phonetics(trim_compounds(tok))
        U32 t = tok;
        if (!(t.size() == 1 && U32(U"_+=").find(t[0]) != U32::npos)) {
          U32 x;
          for (char32_t c : t)
            if (c != '_' && c != '+' && c != '=') x.push_back(c);
          t = x;
        }
        bool only_phon = !t.empty();
        for (char32_t c : t)
          if (U32(U"~?]<").find(c) == U32::npos) only_phon = false;
        if (!only_phon) {
          U32 x;
          for (char32_t c : t)
            if (U32(U"~?]<").find(c) == U32::npos) x.push_back(c);
          t = x;
        }
        lemma += t;
      }
    }
  }
  if (pos == U"V" && lemma != U"ei" && lemma != U"ära") lemma += U"ma";
  return lemma;
}

bool SameVabamorf(const MorphRecord &a, const MorphRecord &b) {
  return a.root == b.root && a.ending == b.ending && a.clitic == b.clitic &&
         a.form == b.form && a.partofspeech == b.partofspeech &&
         a.empty == b.empty;
}

bool SameRecord(const MorphRecord &a, const MorphRecord &b) {
  return SameVabamorf(a, b) && a.lemma == b.lemma &&
         a.normalized_text == b.normalized_text && a.ignore == b.ignore;
}

void AddRecord(std::vector<MorphRecord> &recs, MorphRecord r) {
  for (const MorphRecord &x : recs)
    if (SameRecord(x, r)) return;
  recs.push_back(std::move(r));
}

MorphRecord FromAnalysis(const Analysis &a, const std::optional<U32> &norm) {
  MorphRecord r;
  r.normalized_text = norm;
  r.lemma = FromUtf8(a.lemma);
  r.root = FromUtf8(a.root);
  r.ending = FromUtf8(a.ending);
  r.clitic = FromUtf8(a.clitic);
  r.form = FromUtf8(a.form);
  r.partofspeech = FromUtf8(a.partofspeech);
  return r;
}

MorphRecord EmptyRecord() {
  MorphRecord r;
  r.empty = true;
  return r;
}

bool HasType(const CompoundToken &c, const char *t) {
  return std::find(c.type.begin(), c.type.end(), t) != c.type.end();
}

// PostMorphAnalysisTagger._fix_based_on_compound_tokens()
void FixBasedOnCompoundTokens(std::vector<Word> &words,
                              const std::vector<CompoundToken> &cts) {
  size_t cti = 0;
  for (Word &w : words) {
    if (cti >= cts.size()) break;
    const CompoundToken &ct = cts[cti];
    if (ct.start() != w.span.start || w.span.end != ct.end()) continue;
    if (w.morph.empty() || w.morph[0].empty) {
      ++cti;
      continue;
    }
    if (HasType(ct, "name_with_initial")) {
      for (MorphRecord &r : w.morph) {
        if (r.partofspeech == U"V") continue;
        r.partofspeech = U"H";
        U32 root = Rx("(\\.)\\s+([A-ZÖÄÜÕŽŠ])").Sub(r.root, U"\\1 _\\2");
        root = Rx("([A-ZÖÄÜÕŽŠ]\\.)([A-ZÖÄÜÕŽŠ])").Sub(root, U"\\1 _\\2");
        root = Rx("(\\.\\s+_)([a-zöäüõšž])").Sub(root, [](const Match &m) {
          return m.Group(1) + py::Upper(m.Group(2));
        });
        r.root = root;
      }
    }
    if (HasType(ct, "emoticon"))
      for (MorphRecord &r : w.morph) r.partofspeech = U"Z";
    if (HasType(ct, "www_address") || HasType(ct, "www_address_short"))
      for (MorphRecord &r : w.morph) r.partofspeech = U"H";
    if (HasType(ct, "email"))
      for (MorphRecord &r : w.morph) r.partofspeech = U"H";
    if (HasType(ct, "abbreviation") || HasType(ct, "non_ending_abbreviation"))
      for (MorphRecord &r : w.morph)
        if (r.partofspeech == U"S" || r.partofspeech == U"H") r.partofspeech = U"Y";
    if (HasType(ct, "numeric") || HasType(ct, "percentage")) {
      for (MorphRecord &r : w.morph)
        if (r.partofspeech == U"Y") r.partofspeech = U"N";
    } else if (HasType(ct, "case_ending")) {
      for (MorphRecord &r : w.morph)
        if (r.partofspeech == U"Y" &&
            Rx("^(?=\\D*\\d)[0-9.,\\- ]+$").MatchAt(r.root))
          r.partofspeech = U"N";
    }
    if (HasType(ct, "hashtag") || HasType(ct, "username_mention"))
      for (MorphRecord &r : w.morph) r.partofspeech = U"H";
    ++cti;
  }
}

struct NumberRule {
  U32 number_re;
  std::unique_ptr<Regex> re;
  std::vector<std::pair<U32, std::vector<std::array<U32, 3>>>> by_suffix;
};

const std::vector<NumberRule> &NumberRules() {
  static const std::vector<NumberRule> rules = [] {
    std::vector<NumberRule> out;
    for (const std::vector<U32> &row : data::Rows(data::NumberRules(), 5)) {
      if (out.empty() || out.back().number_re != row[0]) {
        NumberRule r;
        r.number_re = row[0];
        r.re.reset(new Regex(row[0], Dialect::kRegexV0));
        out.push_back(std::move(r));
      }
      auto &bs = out.back().by_suffix;
      auto it = std::find_if(bs.begin(), bs.end(),
                             [&](const auto &p) { return p.first == row[1]; });
      if (it == bs.end()) {
        bs.push_back({row[1], {}});
        it = bs.end() - 1;
      }
      it->second.push_back({row[2], row[3], row[4]});
    }
    return out;
  }();
  return rules;
}

// PostMorphAnalysisTagger.find_analyses_for_numeric_token()
std::vector<MorphRecord> FindAnalysesForNumericToken(const U32 &token) {
  Match m;
  if (!Rx("-?(\\d+\\.?)-?(\\D*)$").MatchAt(token, &m)) return {};
  const U32 number = m.Group(1);
  const U32 ordinal = py::RStrip(number, U".") + U".";
  const U32 ending = m.Group(2);
  U32 number_final = number, ordinal_final = ordinal;
  if (py::StartsWith(token, U"-")) {
    number_final = U"-" + number_final;
    ordinal_final = U"-" + ordinal_final;
  }
  if (py::EndsWith(token, U"-")) {
    number_final += U"-";
    ordinal_final += U"-";
  }
  std::vector<MorphRecord> result;
  for (const NumberRule &rule : NumberRules()) {
    if (!rule.re->MatchAt(number)) continue;
    for (const auto &p : rule.by_suffix) {
      if (p.first != ending) continue;
      for (const auto &a : p.second) {
        MorphRecord r;
        r.root = a[0] == U"O" ? ordinal_final : number_final;
        r.lemma = LemmaFromRoot(r.root, a[0]);
        r.clitic = U"";
        r.partofspeech = a[0];
        r.form = a[1];
        r.ending = a[2];
        result.push_back(std::move(r));
      }
    }
    break;
  }
  return result;
}

// PostMorphAnalysisTagger._rewrite_layer_and_fix()
void RewriteLayerAndFix(std::vector<Word> &words) {
  for (Word &w : words) {
    // _remove_duplicate_morph_spans: keep the last of equal analyses
    std::vector<MorphRecord> annos;
    for (size_t i = 0; i < w.morph.size(); ++i) {
      bool dup = false;
      for (size_t j = i + 1; j < w.morph.size(); ++j)
        if (SameVabamorf(w.morph[i], w.morph[j])) dup = true;
      if (!dup) annos.push_back(w.morph[i]);
    }
    if (annos.empty() || annos[0].empty) {
      MorphRecord e = EmptyRecord();
      if (!w.morph.empty()) e.normalized_text = w.morph[0].normalized_text;
      w.morph = {e};
      continue;
    }
    const std::vector<MorphRecord> records = annos;
    std::vector<MorphRecord> rewritten = records;
    std::map<size_t, std::vector<MorphRecord>> found_all;
    for (size_t rid = 0; rid < rewritten.size(); ++rid) {
      const auto &nw = rewritten[rid].normalized_text;
      if (!nw) continue;
      bool numeric = false;
      for (char32_t c : *nw)
        if (py::IsNumeric(c)) numeric = true;
      if (!numeric) continue;
      std::vector<MorphRecord> found = FindAnalysesForNumericToken(*nw);
      if (!found.empty()) {
        // extra attribute normalized_text comes from the first old record
        for (MorphRecord &r : found) r.normalized_text = records[0].normalized_text;
        found_all[rid] = std::move(found);
      }
    }
    if (!found_all.empty()) {
      std::vector<MorphRecord> next;
      for (size_t i = 0; i < rewritten.size(); ++i) {
        auto it = found_all.find(i);
        if (it == found_all.end())
          next.push_back(rewritten[i]);
        else
          next.insert(next.end(), it->second.begin(), it->second.end());
      }
      rewritten = std::move(next);
    }
    std::vector<MorphRecord> out;
    for (MorphRecord &r : rewritten) {
      r.ignore = false;
      AddRecord(out, r);  // Span.add_annotation drops equal annotations
    }
    w.morph = std::move(out);
  }
}

// VabamorfDisambiguator._change_layer() for one sentence.
void Disambiguate(std::vector<Word> &words, MorphSession &morph) {
  std::vector<RawWord> vm_words;
  std::vector<size_t> vm_index;
  for (size_t i = 0; i < words.size(); ++i) {
    Word &w = words[i];
    if (w.morph.empty() || w.morph[0].empty)
      throw PyError("Unable to perform morphological disambiguation: no analyses");
    bool all = true, any = false;
    for (const MorphRecord &r : w.morph) {
      all = all && r.ignore;
      any = any || r.ignore;
    }
    if (all) continue;
    if (any) throw PyError("Partial ignoring is not implemented");
    RawWord rw;
    std::set<U32> norms;
    for (const MorphRecord &r : w.morph)
      if (r.normalized_text) norms.insert(*r.normalized_text);
    if (norms.size() == 1) {
      rw.text = ToUtf8(*norms.begin());
    } else if (norms.empty()) {
      rw.text = ToUtf8(w.normalized_form ? *w.normalized_form : w.text);
    } else {
      rw.text = ToUtf8(w.text);
    }
    for (const MorphRecord &r : w.morph)
      rw.analysis.push_back({ToUtf8(r.root), ToUtf8(r.ending), ToUtf8(r.clitic),
                             ToUtf8(r.partofspeech), ToUtf8(r.form)});
    vm_words.push_back(std::move(rw));
    vm_index.push_back(i);
  }
  if (vm_words.empty()) return;
  std::vector<WordAnalysis> dis = morph.Disambiguate(vm_words);
  for (size_t k = 0; k < vm_index.size(); ++k) {
    Word &w = words[vm_index[k]];
    std::vector<MorphRecord> next;
    for (const Analysis &a : dis[k].analysis) {
      MorphRecord r = FromAnalysis(a, std::nullopt);
      const MorphRecord *old = nullptr;
      for (const MorphRecord &o : w.morph)
        if (SameVabamorf(o, r)) {
          old = &o;
          break;
        }
      if (!old) throw PyError("Unable to find a matching record");
      r.normalized_text = old->normalized_text;
      AddRecord(next, std::move(r));
    }
    w.morph = std::move(next);
  }
}

struct ReorderRow {
  U32 lemma, ending, clitic, partofspeech, form;
  double prob;
};

const std::unordered_map<U32, std::vector<ReorderRow>> &Reorderings() {
  static const auto table = [] {
    std::unordered_map<U32, std::vector<ReorderRow>> t;
    std::vector<std::vector<U32>> rows = data::Rows(data::Reorderings(), 8);
    // header: text lemma ending clitic partofspeech form prob freq
    for (size_t i = 1; i < rows.size(); ++i) {
      const auto &r = rows[i];
      t[r[0]].push_back({r[1], r[2], r[3], r[4], r[5],
                         std::strtod(ToUtf8(r[6]).c_str(), nullptr)});
    }
    return t;
  }();
  return table;
}

const std::map<U32, long> &PostagFreq() {
  static const auto table = [] {
    std::map<U32, long> t;
    std::vector<std::vector<U32>> rows = data::Rows(data::PostagFreq(), 2);
    for (size_t i = 1; i < rows.size(); ++i)
      t[rows[i][0]] = std::strtol(ToUtf8(rows[i][1]).c_str(), nullptr, 10);
    return t;
  }();
  return table;
}

using Scored = std::pair<MorphRecord, double>;

// MorphAnalysisReorderer._reorder_analyses(add_probs=True)
std::vector<Scored> ReorderBy(const std::vector<MorphRecord> &cur,
                              const std::vector<ReorderRow> &rows) {
  std::vector<Scored> out;
  std::set<size_t> matched;
  for (const ReorderRow &row : rows) {
    for (size_t cid = 0; cid < cur.size(); ++cid) {
      const MorphRecord &c = cur[cid];
      if (c.lemma == row.lemma && c.ending == row.ending &&
          c.clitic == row.clitic && c.partofspeech == row.partofspeech &&
          c.form == row.form) {
        out.push_back({c, row.prob});
        matched.insert(cid);
        break;
      }
    }
  }
  for (size_t cid = 0; cid < cur.size(); ++cid)
    if (!matched.count(cid)) out.push_back({cur[cid], 0.0});
  if (out.size() != cur.size())
    throw PyError("AssertionError in MorphAnalysisReorderer");
  return out;
}

// MorphAnalysisReorderer._reorder_analyses_by_categories(add_probs=True);
// no form-frequency file is configured, so only postag counts matter.
std::pair<bool, std::vector<Scored>> ReorderByCategories(
    const std::vector<MorphRecord> &cur) {
  const auto &freq = PostagFreq();
  long total = 0;
  for (const auto &p : freq) total += p.second;
  struct Item {
    size_t cid;
    long f;
  };
  std::vector<Item> items;
  for (size_t cid = 0; cid < cur.size(); ++cid) {
    auto it = freq.find(cur[cid].partofspeech);
    items.push_back({cid, it == freq.end() ? 0 : it->second});
  }
  std::stable_sort(items.begin(), items.end(),
                   [](const Item &a, const Item &b) { return a.f > b.f; });
  bool changed = false;
  for (size_t i = 0; i < items.size(); ++i)
    if (items[i].cid != i) changed = true;
  std::vector<Scored> out;
  for (const Item &it : items)
    out.push_back({cur[it.cid], static_cast<double>(it.f) / static_cast<double>(total)});
  return {changed, out};
}

// MorphAnalysisReorderer._change_layer()
void Reorder(std::vector<Word> &words) {
  const auto &table = Reorderings();
  for (Word &w : words) {
    if (w.morph.size() == 1) continue;
    std::vector<std::pair<U32, std::vector<MorphRecord>>> groups;
    for (const MorphRecord &r : w.morph) {
      U32 key = r.normalized_text ? *r.normalized_text : w.text;
      auto it = std::find_if(groups.begin(), groups.end(),
                             [&](const auto &g) { return g.first == key; });
      if (it == groups.end()) {
        groups.push_back({key, {}});
        it = groups.end() - 1;
      }
      it->second.push_back(r);
    }
    std::vector<Scored> resortable;
    bool applied = false;
    for (const auto &g : groups) {
      auto it = table.find(g.first);
      if (it == table.end()) it = table.find(py::Lower(g.first));
      if (it != table.end()) {
        std::vector<Scored> r = ReorderBy(g.second, it->second);
        resortable.insert(resortable.end(), r.begin(), r.end());
        applied = true;
      } else {
        auto r = ReorderByCategories(g.second);
        resortable.insert(resortable.end(), r.second.begin(), r.second.end());
        if (r.first) applied = true;
      }
    }
    if (!applied) continue;
    std::stable_sort(resortable.begin(), resortable.end(),
                     [](const Scored &a, const Scored &b) { return a.second > b.second; });
    w.morph.clear();
    for (Scored &s : resortable) w.morph.push_back(std::move(s.first));
  }
}

}  // namespace

// TokensTagger._make_layer()
std::vector<Span> Tokens(const U32 &text) {
  std::vector<Span> spans;
  for (const Match &m : Py("\\w+|[^\\w\\s]+").FindIter(text))
    spans.push_back({m.Start(), m.End()});
  // punctuation postfixes
  const Regex &split = Py(
      "^[!\"#$%&\\'()*+,-./:;<=>?@^_`{|}~\\[\\]«»”“‟„’]{2,}$");
  const Regex &no_split = Py("^(\\.{2,}|[\\?!]+)$");
  std::vector<Span> to_split;
  for (const Span &s : spans) {
    const U32 tok = py::Slice(text, s.start, s.end);
    if (split.MatchAt(tok) && !no_split.MatchAt(tok)) to_split.push_back(s);
  }
  if (!to_split.empty()) {
    std::vector<Span> next;
    for (const Span &s : spans) {
      if (std::find(to_split.begin(), to_split.end(), s) != to_split.end()) {
        for (long i = s.start; i < s.end; ++i) next.push_back({i, i + 1});
      } else {
        next.push_back(s);
      }
    }
    spans = std::move(next);
  }
  // quotes postfixes
  const Regex &quotes = Py(u8"[\"«»ˮ̋“”„‟]+");
  std::map<std::pair<long, long>, std::vector<Span>> q_split;
  for (const Span &s : spans) {
    const U32 tok = py::Slice(text, s.start, s.end);
    if (!quotes.Search(tok)) continue;
    std::vector<std::pair<long, long>> locs;
    for (const Match &m : quotes.FindIter(tok))
      if (m.End() - m.Start() < static_cast<long>(tok.size()))
        locs.push_back({m.Start(), m.End()});
    std::vector<Span> parts;
    for (const auto &q : locs) {
      if (q.first == 0) {
        parts.push_back({s.start + q.first, s.start + q.second});
        if (locs.size() == 1) parts.push_back({s.start + q.second, s.end});
      } else if (q.second == static_cast<long>(tok.size())) {
        if (locs.size() == 1) {
          parts.push_back({s.start, s.start + q.first});
        } else {
          if (parts.empty()) throw PyError("IndexError: list index out of range");
          parts.push_back({parts.back().end, s.start + q.first});
        }
        parts.push_back({s.start + q.first, s.end});
      }
    }
    if (!parts.empty()) q_split[{s.start, s.end}] = parts;
  }
  if (!q_split.empty()) {
    std::vector<Span> next;
    for (const Span &s : spans) {
      auto it = q_split.find({s.start, s.end});
      if (it != q_split.end())
        next.insert(next.end(), it->second.begin(), it->second.end());
      else
        next.push_back(s);
    }
    spans = std::move(next);
  }
  return spans;
}

Text Segment(const U32 &text, MorphSession &morph) {
  Text a;
  a.text = text;
  a.tokens = Tokens(text);
  a.compound_tokens = CompoundTokens(text, a.tokens, morph);

  // WordTagger
  std::set<Span> in_compound;
  std::vector<Word> &words = a.words;
  for (const CompoundToken &ct : a.compound_tokens) {
    Word w;
    w.span = {ct.start(), ct.end()};
    w.normalized_form = ct.normalized;
    words.push_back(std::move(w));
    for (const Span &b : ct.base) in_compound.insert(b);
  }
  for (const Span &t : a.tokens) {
    if (in_compound.count(t)) continue;
    Word w;
    w.span = t;
    words.push_back(std::move(w));
  }
  std::stable_sort(words.begin(), words.end(),
                   [](const Word &x, const Word &y) { return x.span < y.span; });
  for (Word &w : words) w.text = py::Slice(text, w.span.start, w.span.end);
  return a;
}

Text Analyze(const U32 &text, MorphSession &morph) {
  Text a = Segment(text, morph);
  std::vector<Word> words = std::move(a.words);

  // VabamorfAnalyzer (no disambiguation), whole input as one sentence
  std::vector<std::string> word_texts;
  for (const Word &w : words)
    word_texts.push_back(ToUtf8(w.normalized_form ? *w.normalized_form : w.text));
  std::vector<WordAnalysis> res = morph.Analyze(word_texts, false, true, true);
  if (res.size() != words.size())
    throw PyError("AssertionError: analysis count mismatch");
  for (size_t i = 0; i < words.size(); ++i) {
    const U32 used = FromUtf8(res[i].text);
    for (const nk::Analysis &an : res[i].analysis)
      AddRecord(words[i].morph, FromAnalysis(an, used));
    if (words[i].morph.empty()) words[i].morph.push_back(EmptyRecord());
  }

  // PostMorphAnalysisTagger
  FixBasedOnCompoundTokens(words, a.compound_tokens);
  RewriteLayerAndFix(words);
  {
    size_t cti = 0;  // _ignore_specific_compound_tokens()
    for (Word &w : words) {
      if (cti >= a.compound_tokens.size()) break;
      const CompoundToken &ct = a.compound_tokens[cti];
      if (ct.start() != w.span.start || w.span.end != ct.end()) continue;
      if (HasType(ct, "emoticon") || HasType(ct, "xml_tag") ||
          HasType(ct, "hashtag"))
        for (MorphRecord &r : w.morph) r.ignore = true;
      ++cti;
    }
  }
  Disambiguate(words, morph);
  Reorder(words);
  a.words = std::move(words);
  return a;
}

}  // namespace est
}  // namespace nk
