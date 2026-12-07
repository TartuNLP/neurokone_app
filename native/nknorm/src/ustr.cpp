#include "ustr.h"

#include <algorithm>
#include <cstdint>

namespace nk {
namespace {

struct PropRun {
  char32_t start;
  uint16_t flags;
};
struct MapEntry {
  char32_t cp;
  uint32_t offset;
  uint8_t length;
};

#include "gen/unicode_tables.inc"

// Bits written by native/tools/gen_tables.py.
enum : uint16_t {
  kUpper = 1 << 0,
  kLower = 1 << 1,
  kTitle = 1 << 2,
  kAlpha = 1 << 3,
  kDecimal = 1 << 4,
  kDigit = 1 << 5,
  kNumeric = 1 << 6,
  kSpace = 1 << 7,
  kMn = 1 << 8,
  kCaseIgnorable = 1 << 9,
};

uint16_t Flags(char32_t c) {
  if (c >= 0x110000) return 0;
  const PropRun *end = kPropRuns + sizeof(kPropRuns) / sizeof(kPropRuns[0]);
  const PropRun *it = std::upper_bound(
      kPropRuns, end, c,
      [](char32_t v, const PropRun &r) { return v < r.start; });
  return it == kPropRuns ? 0 : (it - 1)->flags;
}

template <size_t N>
const MapEntry *Find(const MapEntry (&map)[N], char32_t c) {
  const MapEntry *end = map + N;
  const MapEntry *it = std::lower_bound(
      map, end, c, [](const MapEntry &e, char32_t v) { return e.cp < v; });
  return (it != end && it->cp == c) ? it : nullptr;
}

template <size_t N, size_t P>
void AppendMapped(U32 &out, const MapEntry (&map)[N], const char32_t (&pool)[P],
                  char32_t c) {
  if (const MapEntry *e = Find(map, c)) {
    out.append(pool + e->offset, e->length);
  } else {
    out.push_back(c);
  }
}

// CPython unicodeobject.c handle_capital_sigma().
char32_t LowerSigma(U32View s, size_t i) {
  long j = static_cast<long>(i) - 1;
  char32_t c = 0;
  while (j >= 0) {
    c = s[j];
    if (!(Flags(c) & kCaseIgnorable)) break;
    --j;
  }
  bool final_sigma = j >= 0 && py::IsCased(c);
  if (final_sigma) {
    size_t k = i + 1;
    while (k < s.size()) {
      c = s[k];
      if (!(Flags(c) & kCaseIgnorable)) break;
      ++k;
    }
    final_sigma = k == s.size() || !py::IsCased(c);
  }
  return final_sigma ? 0x3C2 : 0x3C3;
}

void AppendLower(U32 &out, U32View s, size_t i) {
  if (s[i] == 0x3A3) {
    out.push_back(LowerSigma(s, i));
  } else {
    AppendMapped(out, kLowerMap, kLowerPool, s[i]);
  }
}

}  // namespace

U32 FromUtf8(std::string_view s) {
  U32 out;
  out.reserve(s.size());
  size_t i = 0;
  const size_t n = s.size();
  while (i < n) {
    const unsigned char b0 = static_cast<unsigned char>(s[i]);
    if (b0 < 0x80) {
      out.push_back(b0);
      ++i;
      continue;
    }
    int len = 0;
    char32_t cp = 0, min = 0;
    if (b0 >= 0xC2 && b0 <= 0xDF) {
      len = 2, cp = b0 & 0x1F, min = 0x80;
    } else if (b0 >= 0xE0 && b0 <= 0xEF) {
      len = 3, cp = b0 & 0x0F, min = 0x800;
    } else if (b0 >= 0xF0 && b0 <= 0xF4) {
      len = 4, cp = b0 & 0x07, min = 0x10000;
    } else {
      out.push_back(0xFFFD);
      ++i;
      continue;
    }
    int k = 1;
    for (; k < len && i + k < n; ++k) {
      const unsigned char b = static_cast<unsigned char>(s[i + k]);
      if ((b & 0xC0) != 0x80) break;
      cp = (cp << 6) | (b & 0x3F);
    }
    if (k < len || cp < min || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) {
      out.push_back(0xFFFD);
      i += k > 1 ? k : 1;
      continue;
    }
    out.push_back(cp);
    i += len;
  }
  return out;
}

std::string ToUtf8(U32View s) {
  std::string out;
  out.reserve(s.size());
  for (char32_t c : s) {
    if (c < 0x80) {
      out.push_back(static_cast<char>(c));
    } else if (c < 0x800) {
      out.push_back(static_cast<char>(0xC0 | (c >> 6)));
      out.push_back(static_cast<char>(0x80 | (c & 0x3F)));
    } else if (c < 0x10000) {
      out.push_back(static_cast<char>(0xE0 | (c >> 12)));
      out.push_back(static_cast<char>(0x80 | ((c >> 6) & 0x3F)));
      out.push_back(static_cast<char>(0x80 | (c & 0x3F)));
    } else {
      out.push_back(static_cast<char>(0xF0 | (c >> 18)));
      out.push_back(static_cast<char>(0x80 | ((c >> 12) & 0x3F)));
      out.push_back(static_cast<char>(0x80 | ((c >> 6) & 0x3F)));
      out.push_back(static_cast<char>(0x80 | (c & 0x3F)));
    }
  }
  return out;
}

namespace py {

bool IsUpper(char32_t c) { return Flags(c) & kUpper; }
bool IsLower(char32_t c) { return Flags(c) & kLower; }
bool IsTitle(char32_t c) { return Flags(c) & kTitle; }
bool IsCased(char32_t c) { return Flags(c) & (kUpper | kLower | kTitle); }
bool IsAlpha(char32_t c) { return Flags(c) & kAlpha; }
bool IsDecimal(char32_t c) { return Flags(c) & kDecimal; }
bool IsDigit(char32_t c) { return Flags(c) & kDigit; }
bool IsNumeric(char32_t c) { return Flags(c) & kNumeric; }
bool IsSpace(char32_t c) { return Flags(c) & kSpace; }

U32 Lower(U32View s) {
  U32 out;
  out.reserve(s.size());
  for (size_t i = 0; i < s.size(); ++i) AppendLower(out, s, i);
  return out;
}

U32 Upper(U32View s) {
  U32 out;
  out.reserve(s.size());
  for (char32_t c : s) AppendMapped(out, kUpperMap, kUpperPool, c);
  return out;
}

// CPython >= 3.8 do_capitalize(): title-case the first character, lower-case
// the rest (with the final-sigma rule).
U32 Capitalize(U32View s) {
  U32 out;
  if (s.empty()) return out;
  out.reserve(s.size());
  AppendMapped(out, kTitleMap, kTitlePool, s[0]);
  for (size_t i = 1; i < s.size(); ++i) AppendLower(out, s, i);
  return out;
}

bool IsUpper(U32View s) {
  bool cased = false;
  for (char32_t c : s) {
    if (IsLower(c) || IsTitle(c)) return false;
    if (!cased && IsUpper(c)) cased = true;
  }
  return cased;
}

bool IsLower(U32View s) {
  bool cased = false;
  for (char32_t c : s) {
    if (IsUpper(c) || IsTitle(c)) return false;
    if (!cased && IsLower(c)) cased = true;
  }
  return cased;
}

bool IsTitle(U32View s) {
  bool cased = false, previous_is_cased = false;
  for (char32_t c : s) {
    if (IsUpper(c) || IsTitle(c)) {
      if (previous_is_cased) return false;
      previous_is_cased = cased = true;
    } else if (IsLower(c)) {
      if (!previous_is_cased) return false;
      previous_is_cased = cased = true;
    } else {
      previous_is_cased = false;
    }
  }
  return cased;
}

bool IsAlpha(U32View s) {
  if (s.empty()) return false;
  for (char32_t c : s)
    if (!IsAlpha(c)) return false;
  return true;
}

bool IsSpace(U32View s) {
  if (s.empty()) return false;
  for (char32_t c : s)
    if (!IsSpace(c)) return false;
  return true;
}

U32 Strip(U32View s) {
  size_t a = 0, b = s.size();
  while (a < b && IsSpace(s[a])) ++a;
  while (b > a && IsSpace(s[b - 1])) --b;
  return U32(s.substr(a, b - a));
}

U32 Strip(U32View s, U32View chars) {
  size_t a = 0, b = s.size();
  while (a < b && chars.find(s[a]) != U32View::npos) ++a;
  while (b > a && chars.find(s[b - 1]) != U32View::npos) --b;
  return U32(s.substr(a, b - a));
}

U32 LStrip(U32View s, U32View chars) {
  size_t a = 0;
  while (a < s.size() && chars.find(s[a]) != U32View::npos) ++a;
  return U32(s.substr(a));
}

U32 RStrip(U32View s, U32View chars) {
  size_t b = s.size();
  while (b > 0 && chars.find(s[b - 1]) != U32View::npos) --b;
  return U32(s.substr(0, b));
}

std::vector<U32> Split(U32View s) {
  std::vector<U32> out;
  size_t i = 0;
  while (i < s.size()) {
    while (i < s.size() && IsSpace(s[i])) ++i;
    if (i >= s.size()) break;
    size_t j = i;
    while (j < s.size() && !IsSpace(s[j])) ++j;
    out.emplace_back(s.substr(i, j - i));
    i = j;
  }
  return out;
}

std::vector<U32> Split(U32View s, U32View sep) {
  if (sep.empty()) throw PyError("ValueError: empty separator");
  std::vector<U32> out;
  size_t start = 0;
  for (;;) {
    size_t pos = s.find(sep, start);
    if (pos == U32View::npos) {
      out.emplace_back(s.substr(start));
      return out;
    }
    out.emplace_back(s.substr(start, pos - start));
    start = pos + sep.size();
  }
}

U32 Join(const std::vector<U32> &parts, U32View sep) {
  U32 out;
  for (size_t i = 0; i < parts.size(); ++i) {
    if (i) out.append(sep);
    out.append(parts[i]);
  }
  return out;
}

U32 JoinChars(U32View s, U32View sep) {
  U32 out;
  for (size_t i = 0; i < s.size(); ++i) {
    if (i) out.append(sep);
    out.push_back(s[i]);
  }
  return out;
}

U32 Replace(U32View s, U32View old_s, U32View new_s) {
  if (old_s.empty()) {
    // Python inserts new_s between every character and at both ends.
    U32 out(new_s);
    for (char32_t c : s) {
      out.push_back(c);
      out.append(new_s);
    }
    return out;
  }
  U32 out;
  size_t start = 0;
  for (;;) {
    size_t pos = s.find(old_s, start);
    if (pos == U32View::npos) {
      out.append(s.substr(start));
      return out;
    }
    out.append(s.substr(start, pos - start));
    out.append(new_s);
    start = pos + old_s.size();
  }
}

size_t Count(U32View s, U32View sub) {
  if (sub.empty()) return s.size() + 1;
  size_t n = 0, start = 0;
  for (;;) {
    size_t pos = s.find(sub, start);
    if (pos == U32View::npos) return n;
    ++n;
    start = pos + sub.size();
  }
}

bool StartsWith(U32View s, U32View prefix) {
  return s.size() >= prefix.size() && s.substr(0, prefix.size()) == prefix;
}

bool EndsWith(U32View s, U32View suffix) {
  return s.size() >= suffix.size() &&
         s.substr(s.size() - suffix.size()) == suffix;
}

bool Contains(U32View s, U32View sub) { return s.find(sub) != U32View::npos; }

U32 Slice(U32View s, long a, long b) {
  const long n = static_cast<long>(s.size());
  if (a < 0) a = std::max(0L, a + n);
  if (b < 0) b = std::max(0L, b + n);
  a = std::min(a, n);
  b = std::min(b, n);
  if (b <= a) return U32();
  return U32(s.substr(a, b - a));
}

U32 SliceFrom(U32View s, long a) {
  return Slice(s, a, static_cast<long>(s.size()));
}

char32_t At(U32View s, long i) {
  const long n = static_cast<long>(s.size());
  if (i < 0) i += n;
  if (i < 0 || i >= n) throw PyError("IndexError: string index out of range");
  return s[i];
}

U32 StripCombining(U32View s) {
  U32 out;
  out.reserve(s.size());
  for (char32_t c : s) {
    if (c >= 0xAC00 && c <= 0xD7A3) {
      // Hangul syllable: canonical decomposition into conjoining jamo.
      const char32_t si = c - 0xAC00;
      out.push_back(0x1100 + si / 588);
      out.push_back(0x1161 + (si % 588) / 28);
      if (si % 28) out.push_back(0x11A7 + si % 28);
      continue;
    }
    AppendMapped(out, kStripMap, kStripPool, c);
  }
  return out;
}

U32 IntToStr(long n) {
  std::string s = std::to_string(n);
  return U32(s.begin(), s.end());
}

}  // namespace py
}  // namespace nk
