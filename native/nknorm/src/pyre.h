// Python-compatible regular expressions on top of PCRE2 (32-bit code units).
//
// tts_preprocess_et uses Python's `re`; EstNLTK uses the `regex` module in
// VERSION0 mode. Both are backtracking engines with Perl syntax, so PCRE2 runs
// their patterns unchanged except for the character classes whose Unicode
// definitions differ between the three engines. The constructor rewrites
// those (\w \W \s \S \d \D \b \B, plus \Z and \uXXXX) into explicit classes
// for the chosen dialect, and strips VERBOSE-mode whitespace and comments the
// way Python does. Methods mirror Python's: Search/Match/FullMatch/FindIter/
// Sub/Split, including the 3.7+ rules for empty matches.
#pragma once

#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <utility>
#include <vector>

#include "ustr.h"

namespace nk {
namespace re {

enum class Dialect {
  kPython,   // stdlib `re`, str patterns
  kRegexV0,  // third-party `regex`, VERSION0
};

enum Flags : uint32_t {
  kNoFlags = 0,
  kVerbose = 1,
};

class Match {
 public:
  bool Matched(int g = 0) const { return spans_[g].first >= 0; }
  long Start(int g = 0) const { return spans_[g].first; }
  long End(int g = 0) const { return spans_[g].second; }
  // Python's m.group(g); an unmatched group gives "" (Python: None) — use
  // Matched() where the difference matters.
  U32 Group(int g = 0) const;
  int GroupCount() const { return static_cast<int>(spans_.size()) - 1; }
  const U32 &Subject() const { return *subject_; }

 private:
  friend class Regex;
  const U32 *subject_ = nullptr;
  std::vector<std::pair<long, long>> spans_;
};

class Regex {
 public:
  // pattern is UTF-8. Throws std::runtime_error if PCRE2 rejects it.
  Regex(const std::string &pattern, Dialect dialect = Dialect::kPython,
        uint32_t flags = kNoFlags);
  Regex(const U32 &pattern, Dialect dialect = Dialect::kPython,
        uint32_t flags = kNoFlags);
  ~Regex();
  Regex(const Regex &) = delete;
  Regex &operator=(const Regex &) = delete;

  // pattern.search(s, pos)
  bool Search(const U32 &s, Match *m = nullptr, size_t pos = 0) const;
  // pattern.match(s, pos)
  bool MatchAt(const U32 &s, Match *m = nullptr, size_t pos = 0) const;
  // pattern.fullmatch(s)
  bool FullMatch(const U32 &s, Match *m = nullptr) const;
  // pattern.finditer(s)
  std::vector<Match> FindIter(const U32 &s) const;
  // pattern.sub(repl, s) with a Python replacement template.
  U32 Sub(const U32 &s, const U32 &repl) const;
  // pattern.sub(fn, s)
  U32 Sub(const U32 &s, const std::function<U32(const Match &)> &fn) const;
  // pattern.split(s)
  std::vector<U32> Split(const U32 &s) const;

  int GroupCount() const { return groups_; }
  // The PCRE2 pattern after translation (for diagnostics and tests).
  const U32 &Translated() const { return translated_; }

 private:
  bool Exec(const U32 &s, size_t pos, uint32_t options, Match *m) const;
  void Compile(const U32 &pattern, Dialect dialect, uint32_t flags);

  struct Code;
  std::unique_ptr<Code> code_;
  int groups_ = 0;
  U32 translated_;
};

// re.escape() of Python >= 3.7.
U32 Escape(const U32 &s);

// Expands a Python replacement template for match m (re._expand).
U32 Expand(const Match &m, const U32 &templ);

}  // namespace re
}  // namespace nk
