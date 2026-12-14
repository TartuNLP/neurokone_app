// UTF-32 strings with CPython 3.11 `str` semantics.
//
// The normaliser is a port of Python code, so every string operation it does
// (lower(), isupper(), split(), strip(), slicing, ...) has to behave exactly
// like CPython's, including on non-ASCII text. Working in UTF-32 makes every
// index a code point, like Python str indices and EstNLTK span offsets.
#pragma once

#include <cstddef>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace nk {

using U32 = std::u32string;
using U32View = std::u32string_view;

// Invalid UTF-8 becomes U+FFFD, one per maximal invalid subsequence.
U32 FromUtf8(std::string_view s);
std::string ToUtf8(U32View s);

// Python-semantics failure (IndexError, KeyError, ...): the reference raises,
// so the port raises too and the C API reports the sentence as failed.
struct PyError : std::runtime_error {
  using std::runtime_error::runtime_error;
};

namespace py {

// Single code point predicates (CPython's _PyUnicode_Is*).
bool IsUpper(char32_t c);
bool IsLower(char32_t c);
bool IsTitle(char32_t c);
bool IsCased(char32_t c);
bool IsAlpha(char32_t c);
bool IsDecimal(char32_t c);
bool IsDigit(char32_t c);
bool IsNumeric(char32_t c);
bool IsSpace(char32_t c);

// str methods.
U32 Lower(U32View s);
U32 Upper(U32View s);
U32 Capitalize(U32View s);
bool IsUpper(U32View s);
bool IsLower(U32View s);
bool IsTitle(U32View s);
bool IsAlpha(U32View s);
bool IsSpace(U32View s);

U32 Strip(U32View s);                    // whitespace
U32 Strip(U32View s, U32View chars);
U32 LStrip(U32View s, U32View chars);
U32 RStrip(U32View s, U32View chars);
std::vector<U32> Split(U32View s);       // on whitespace runs, no empties
std::vector<U32> Split(U32View s, U32View sep);
U32 Join(const std::vector<U32> &parts, U32View sep);
U32 JoinChars(U32View s, U32View sep);   // sep.join(s)
U32 Replace(U32View s, U32View old_s, U32View new_s);
size_t Count(U32View s, U32View sub);
bool StartsWith(U32View s, U32View prefix);
bool EndsWith(U32View s, U32View suffix);
bool Contains(U32View s, U32View sub);

// s[a:b] with Python's clamping and negative indices.
U32 Slice(U32View s, long a, long b);
U32 SliceFrom(U32View s, long a);
// s[i] with negative indices; raises PyError (IndexError) when out of range.
char32_t At(U32View s, long i);

// ''.join(c for c in unicodedata.normalize('NFD', s)
//         if unicodedata.category(c) != 'Mn')
U32 StripCombining(U32View s);

// str(n)
U32 IntToStr(long n);

}  // namespace py

inline U32 operator""_u(const char32_t *s, size_t n) { return U32(s, n); }

}  // namespace nk
