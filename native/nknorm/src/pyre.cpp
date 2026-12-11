#include "pyre.h"

#include <stdexcept>

#define PCRE2_CODE_UNIT_WIDTH 32
#define PCRE2_STATIC
#include "pcre2.h"

namespace nk {
namespace re {
namespace {

// Class bodies (without brackets) generated from the reference interpreter
// by native/tools/gen_tables.py.
#include "gen/regex_classes.inc"

// Python re: \w is str.isalnum() or '_', which is exactly L + N + '_'.
// regex V0: \w is UTS #18 "word": Alphabetic + Mark + Nd + Pc + Join_Control.
// gen_tables.py verifies both against the reference interpreter.
const char32_t kPyWord[] = U"\\p{L}\\p{N}_";
const char32_t kRxWord[] =
    U"\\p{Alphabetic}\\p{M}\\p{Nd}\\p{Pc}\\x{200C}\\x{200D}";

[[noreturn]] void Fail(const std::string &what, const U32 &pattern) {
  throw std::runtime_error(what + " in pattern: " + ToUtf8(pattern));
}

bool IsHex(char32_t c) {
  return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') ||
         (c >= 'A' && c <= 'F');
}

// Rewrites a Python/regex-V0 pattern into an equivalent PCRE2 pattern.
U32 Translate(const U32 &p, Dialect dialect, bool verbose) {
  const U32 word = dialect == Dialect::kPython ? kPyWord : kRxWord;
  const U32 space = FromUtf8(dialect == Dialect::kPython ? kPySpaceClass
                                                         : kRxSpaceClass);
  const U32 boundary = U"(?:(?<=[" + word + U"])(?![" + word + U"])|(?<![" +
                       word + U"])(?=[" + word + U"]))";
  const U32 non_boundary = U"(?:(?<=[" + word + U"])(?=[" + word + U"])|(?<![" +
                           word + U"])(?![" + word + U"]))";
  U32 out;
  const size_t n = p.size();
  size_t i = 0;
  bool in_class = false;

  // \uXXXX / \UXXXXXXXX (Python) -> \x{...}
  auto unicode_escape = [&](size_t digits) {
    if (i + 2 + digits > n) Fail("truncated \\u escape", p);
    U32 hex = p.substr(i + 2, digits);
    for (char32_t c : hex)
      if (!IsHex(c)) Fail("bad \\u escape", p);
    out += U"\\x{" + hex + U"}";
    i += 2 + digits;
  };

  while (i < n) {
    const char32_t c = p[i];
    if (in_class) {
      if (c == '\\' && i + 1 < n) {
        const char32_t e = p[i + 1];
        switch (e) {
          case 'w': out += word; i += 2; continue;
          case 's': out += space; i += 2; continue;
          case 'd': out += U"\\p{Nd}"; i += 2; continue;
          case 'D': out += U"\\P{Nd}"; i += 2; continue;
          case 'W':
          case 'S':
            Fail("negated class escape inside [] is not supported", p);
          case 'u': unicode_escape(4); continue;
          case 'U': unicode_escape(8); continue;
          default:
            out += c;
            out += e;
            i += 2;
            continue;
        }
      }
      if (c == '[') {
        out += U"\\[";  // literal in Python; PCRE2 would see [:class:]
      } else {
        out += c;
        if (c == ']') in_class = false;
      }
      ++i;
      continue;
    }
    if (verbose) {
      if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\v' ||
          c == '\f') {
        ++i;
        continue;
      }
      if (c == '#') {
        while (i < n && p[i] != '\n') ++i;
        continue;
      }
    }
    if (c == '\\' && i + 1 < n) {
      const char32_t e = p[i + 1];
      switch (e) {
        case 'w': out += U"[" + word + U"]"; break;
        case 'W': out += U"[^" + word + U"]"; break;
        case 's': out += U"[" + space + U"]"; break;
        case 'S': out += U"[^" + space + U"]"; break;
        case 'd': out += U"\\p{Nd}"; break;
        case 'D': out += U"\\P{Nd}"; break;
        case 'b': out += boundary; break;
        case 'B': out += non_boundary; break;
        case 'Z': out += U"\\z"; break;
        case 'u': unicode_escape(4); continue;
        case 'U': unicode_escape(8); continue;
        default:
          out += c;
          out += e;
          break;
      }
      i += 2;
      continue;
    }
    if (c == '[') {
      out += c;
      ++i;
      in_class = true;
      if (i < n && p[i] == '^') out += p[i++];
      if (i < n && p[i] == ']') {  // leading ']' is a literal in Python
        out += U"\\]";
        ++i;
      }
      continue;
    }
    out += c;
    ++i;
  }
  return out;
}

pcre2_match_context *MatchContext() {
  // Bounded backtracking so a pathological input fails instead of hanging
  // or exhausting memory inside the speech extension.
  static pcre2_match_context *ctx = [] {
    pcre2_match_context *c = pcre2_match_context_create(nullptr);
    pcre2_set_match_limit(c, 5000000);
    pcre2_set_heap_limit(c, 32 * 1024);  // KiB
    return c;
  }();
  return ctx;
}

}  // namespace

struct Regex::Code {
  pcre2_code *code = nullptr;
  ~Code() { pcre2_code_free(code); }
};

U32 Match::Group(int g) const {
  if (g < 0 || g >= static_cast<int>(spans_.size()))
    throw PyError("IndexError: no such group");
  if (spans_[g].first < 0) return U32();
  return subject_->substr(spans_[g].first, spans_[g].second - spans_[g].first);
}

Regex::Regex(const std::string &pattern, Dialect dialect, uint32_t flags) {
  Compile(FromUtf8(pattern), dialect, flags);
}

Regex::Regex(const U32 &pattern, Dialect dialect, uint32_t flags) {
  Compile(pattern, dialect, flags);
}

Regex::~Regex() = default;

void Regex::Compile(const U32 &pattern, Dialect dialect, uint32_t flags) {
  translated_ = Translate(pattern, dialect, flags & kVerbose);
  int err = 0;
  PCRE2_SIZE erroff = 0;
  code_.reset(new Code);
  code_->code = pcre2_compile(
      reinterpret_cast<PCRE2_SPTR>(translated_.data()), translated_.size(),
      PCRE2_UTF | PCRE2_UCP, &err, &erroff, nullptr);
  if (!code_->code) {
    PCRE2_UCHAR buf[256];
    pcre2_get_error_message(err, buf, 256);
    U32 msg;
    for (PCRE2_UCHAR *q = buf; *q; ++q) msg.push_back(*q);
    Fail("PCRE2: " + ToUtf8(msg) + " at " + std::to_string(erroff),
         translated_);
  }
  uint32_t count = 0;
  pcre2_pattern_info(code_->code, PCRE2_INFO_CAPTURECOUNT, &count);
  groups_ = static_cast<int>(count);
}

bool Regex::Exec(const U32 &s, size_t pos, uint32_t options, Match *m) const {
  pcre2_match_data *md =
      pcre2_match_data_create_from_pattern(code_->code, nullptr);
  if (!md) throw std::bad_alloc();
  const int rc = pcre2_match(code_->code, reinterpret_cast<PCRE2_SPTR>(s.data()),
                             s.size(), pos, options | PCRE2_NO_UTF_CHECK, md,
                             MatchContext());
  if (rc == PCRE2_ERROR_NOMATCH) {
    pcre2_match_data_free(md);
    return false;
  }
  if (rc < 0) {
    pcre2_match_data_free(md);
    throw std::runtime_error("PCRE2 match error " + std::to_string(rc));
  }
  if (m) {
    const PCRE2_SIZE *ov = pcre2_get_ovector_pointer(md);
    m->subject_ = &s;
    m->spans_.assign(groups_ + 1, {-1, -1});
    for (int g = 0; g <= groups_ && g < rc; ++g) {
      if (ov[2 * g] != PCRE2_UNSET)
        m->spans_[g] = {static_cast<long>(ov[2 * g]),
                        static_cast<long>(ov[2 * g + 1])};
    }
  }
  pcre2_match_data_free(md);
  return true;
}

bool Regex::Search(const U32 &s, Match *m, size_t pos) const {
  if (pos > s.size()) return false;
  return Exec(s, pos, 0, m);
}

bool Regex::MatchAt(const U32 &s, Match *m, size_t pos) const {
  if (pos > s.size()) return false;
  return Exec(s, pos, PCRE2_ANCHORED, m);
}

bool Regex::FullMatch(const U32 &s, Match *m) const {
  return Exec(s, 0, PCRE2_ANCHORED | PCRE2_ENDANCHORED, m);
}

// Python >= 3.7: after an empty match at p, the next match may not be empty
// at p; matches adjacent to a previous non-empty match are allowed.
std::vector<Match> Regex::FindIter(const U32 &s) const {
  std::vector<Match> out;
  size_t pos = 0;
  bool last_empty = false;
  while (pos <= s.size()) {
    Match m;
    if (last_empty) {
      if (Exec(s, pos, PCRE2_NOTEMPTY_ATSTART | PCRE2_ANCHORED, &m)) {
        pos = m.End();
        last_empty = false;
        out.push_back(std::move(m));
        continue;
      }
      if (pos >= s.size()) break;
      ++pos;
      last_empty = false;
    }
    if (!Exec(s, pos, 0, &m)) break;
    last_empty = m.Start() == m.End();
    pos = m.End();
    out.push_back(std::move(m));
  }
  return out;
}

U32 Regex::Sub(const U32 &s, const U32 &repl) const {
  return Sub(s, [&repl](const Match &m) { return Expand(m, repl); });
}

U32 Regex::Sub(const U32 &s,
               const std::function<U32(const Match &)> &fn) const {
  std::vector<Match> matches = FindIter(s);
  if (matches.empty()) return s;
  U32 out;
  long last = 0;
  for (const Match &m : matches) {
    out.append(s, last, m.Start() - last);
    out += fn(m);
    last = m.End();
  }
  out.append(s, last, U32::npos);
  return out;
}

std::vector<U32> Regex::Split(const U32 &s) const {
  std::vector<U32> out;
  long last = 0;
  for (const Match &m : FindIter(s)) {
    out.push_back(s.substr(last, m.Start() - last));
    for (int g = 1; g <= m.GroupCount(); ++g) out.push_back(m.Group(g));
    last = m.End();
  }
  out.push_back(s.substr(last));
  return out;
}

U32 Escape(const U32 &s) {
  static const U32 special = U"()[]{}?*+-|^$\\.&~# \t\n\r\v\f";
  U32 out;
  for (char32_t c : s) {
    if (special.find(c) != U32::npos) out.push_back('\\');
    out.push_back(c);
  }
  return out;
}

// sre_parse.parse_template + expand_template (Python 3.11).
U32 Expand(const Match &m, const U32 &t) {
  auto is_digit = [](char32_t c) { return c >= '0' && c <= '9'; };
  auto is_oct = [](char32_t c) { return c >= '0' && c <= '7'; };
  auto is_letter = [](char32_t c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
  };
  U32 out;
  size_t i = 0;
  const size_t n = t.size();
  while (i < n) {
    const char32_t c = t[i];
    if (c != '\\') {
      out.push_back(c);
      ++i;
      continue;
    }
    if (i + 1 >= n) throw PyError("re.error: bad escape (end of pattern)");
    const char32_t e = t[i + 1];
    if (e == 'g') {
      if (i + 2 >= n || t[i + 2] != '<') throw PyError("re.error: missing <");
      size_t close = t.find('>', i + 3);
      if (close == U32::npos) throw PyError("re.error: missing >");
      U32 name = t.substr(i + 3, close - i - 3);
      bool numeric = !name.empty();
      for (char32_t d : name)
        if (!is_digit(d)) numeric = false;
      if (!numeric) throw PyError("re.error: named groups are not supported");
      int g = std::stoi(ToUtf8(name));
      if (g > m.GroupCount()) throw PyError("re.error: invalid group reference");
      out += m.Group(g);
      i = close + 1;
      continue;
    }
    if (e == '0') {
      // octal escape: \0 plus up to two more octal digits
      size_t j = i + 2;
      char32_t v = 0;
      for (int k = 0; k < 2 && j < n && is_oct(t[j]); ++k, ++j) v = v * 8 + (t[j] - '0');
      out.push_back(v);
      i = j;
      continue;
    }
    if (is_digit(e)) {
      if (i + 2 < n && is_digit(t[i + 2])) {
        if (is_oct(e) && is_oct(t[i + 2]) && i + 3 < n && is_oct(t[i + 3])) {
          char32_t v = (e - '0') * 64 + (t[i + 2] - '0') * 8 + (t[i + 3] - '0');
          if (v > 0377) throw PyError("re.error: octal escape out of range");
          out.push_back(v);
          i += 4;
          continue;
        }
        int g = (e - '0') * 10 + (t[i + 2] - '0');
        if (g > m.GroupCount()) throw PyError("re.error: invalid group reference");
        out += m.Group(g);
        i += 3;
        continue;
      }
      int g = e - '0';
      if (g > m.GroupCount()) throw PyError("re.error: invalid group reference");
      out += m.Group(g);
      i += 2;
      continue;
    }
    switch (e) {
      case 'a': out.push_back(0x07); break;
      case 'b': out.push_back(0x08); break;
      case 'f': out.push_back(0x0C); break;
      case 'n': out.push_back(0x0A); break;
      case 'r': out.push_back(0x0D); break;
      case 't': out.push_back(0x09); break;
      case 'v': out.push_back(0x0B); break;
      case '\\': out.push_back('\\'); break;
      default:
        if (is_letter(e)) throw PyError("re.error: bad escape in template");
        // Python keeps unknown non-letter escapes verbatim (both chars).
        out.push_back('\\');
        out.push_back(e);
    }
    i += 2;
  }
  return out;
}

}  // namespace re
}  // namespace nk
