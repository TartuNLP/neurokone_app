// Port of tts_preprocess_et 1.1.0 (convert.py, utils.py, assets.py; MIT,
// TartuNLP). Each function names the Python it ports; Python quirks are kept
// on purpose ("quirk"), because the TTS models were trained on its output.
// One deliberate change: digit grouping in PreProcess().
#include "tts.h"

#include <algorithm>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <unordered_map>
#include <utility>
#include <vector>

#include "data.h"
#include "estnltk.h"
#include "pyre.h"

namespace nk {
namespace tts {
namespace {

using re::Match;
using re::Regex;

const Regex &Py(const U32 &pattern) {
  static std::mutex mu;
  static std::map<U32, std::unique_ptr<Regex>> cache;
  std::lock_guard<std::mutex> lock(mu);
  auto it = cache.find(pattern);
  if (it == cache.end())
    it = cache.emplace(pattern, std::unique_ptr<Regex>(new Regex(pattern))).first;
  return *it->second;
}

bool PyMatch(const U32 &pattern, const U32 &s) { return Py(pattern).MatchAt(s); }
bool PySearch(const U32 &pattern, const U32 &s) { return Py(pattern).Search(s); }
U32 PySub(const U32 &pattern, const U32 &repl, const U32 &s) {
  return Py(pattern).Sub(s, repl);
}
U32 PySub(const U32 &pattern, const std::function<U32(const Match &)> &fn,
          const U32 &s) {
  return Py(pattern).Sub(s, fn);
}

template <class T>
bool In(const T &value, std::initializer_list<T> list) {
  return std::find(list.begin(), list.end(), value) != list.end();
}
bool In(const U32 &value, std::initializer_list<const char32_t *> list) {
  for (const char32_t *s : list)
    if (value == s) return true;
  return false;
}

// ---------------------------------------------------------------------------
// assets.py
// ---------------------------------------------------------------------------
const std::map<U32, U32> &AudibleSymbols() {
  static const std::map<U32, U32> m = {
      {U"@", U"ät"},      {U"$", U"dollar"},   {U"%", U"protsent"},
      {U"&", U"ja"},      {U"+", U"pluss"},    {U"=", U"võrdub"},
      {U"€", U"euro"},    {U"£", U"nael"},     {U"§", U"paragrahv"},
      {U"°", U"kraad"},   {U"±", U"pluss miinus"}, {U"‰", U"promill"},
      {U"×", U"korda"},   {U"x", U"korda"},    {U"*", U"korda"},
      {U"∙", U"korda"},   {U":", U"jagada"},   {U"-", U"miinus"}};
  return m;
}
bool IsAudible(const U32 &s) { return AudibleSymbols().count(s) > 0; }

const std::vector<U32> kConnecting = {U"×", U"x", U"*", U":", U"-"};

// Ordered: post_process() iterates it.
const std::vector<std::pair<U32, U32>> kLastResort = {
    {U"@", U" ätt "},          {U"=", U" võrdub "},   {U"/", U" kaldkriips "},
    {U"(", U" sulgudes "},     {U"[", U" nurksulgudes "},
    {U"{", U" looksulgudes "}, {U"#", U" trellid "},  {U"*", U" tärn "},
    {U"&", U" ampersand "},    {U"%", U" protsent "}, {U"_", U" allkriips "}};

const std::vector<U32> kUnits = {
    U"$",   U"%",   U"‰",   U"€",   U"£",   U"°",   U"a",    U"atm",  U"km",
    U"km²", U"m",   U"m²",  U"m³",  U"mbar", U"cm", U"ct",   U"d",    U"dB",
    U"eks", U"h",   U"ha",  U"hj",  U"hl",  U"Hz",  U"mm",   U"tk",   U"p",
    U"rbl", U"rm",  U"lk",  U"pk",  U"s",   U"sl",  U"spl",  U"sek",  U"tk",
    U"tl",  U"kr",  U"min", U"t",   U"mln", U"mld", U"mg",   U"g",    U"kg",
    U"ml",  U"l",   U"cl",  U"dl",  U"V",   U"Hz",  U"W",    U"kW",   U"kWh",
    U"kHz", U"MHz", U"μg",  U"mol", U"nmol"};
bool IsUnit(const U32 &s) {
  return std::find(kUnits.begin(), kUnits.end(), s) != kUnits.end();
}

const std::vector<U32> kGenitivePrepositions = {U"üle", U"alla"};
const std::vector<U32> kGenitivePostpositions = {
    U"võrra", U"ümber", U"pealt", U"peale", U"ringis", U"paiku", U"aegu", U"eest"};
const std::vector<U32> kNominativePreceding = {U"kell", U"number", U"aasta",
                                               U"kl",   U"nr",     U"a"};
template <class C>
bool Has(const C &c, const U32 &s) {
  return std::find(c.begin(), c.end(), s) != c.end();
}

const std::map<U32, U32> &Abbreviations() {
  static const std::map<U32, U32> m = {
      {U"apr", U"aprill"}, {U"aug", U"august"}, {U"aü", U"ametiühing"},
      {U"C", U"Celsius"}, {U"ca", U"tsirka"}, {U"Ca", U"CA"}, {U"CA", U"CA"},
      {U"cl", U"sentiliiter"}, {U"cm", U"sentimeeter"}, {U"dB", U"detsibell"},
      {U"dets", U"detsember"}, {U"dl", U"detsiliiter"}, {U"dr", U"doktor"},
      {U"e.m.a", U"enne meie ajaarvamist"}, {U"eKr", U"enne Kristuse sündi"},
      {U"EUR", U"euro"}, {U"hj", U"hobujõud"}, {U"hr", U"härra"},
      {U"hrl", U"harilikult"}, {U"Hz", U"herts"}, {U"IK", U"isikukood"},
      {U"ingl", U"inglise keeles"}, {U"j.a", U"juures asuv"},
      {U"jaan", U"jaanuar"}, {U"jj", U"ja järgmine"}, {U"jm", U"ja muud"},
      {U"jms", U"ja muud sellised"}, {U"jmt", U"ja mitmed teised"},
      {U"jn", U"joonis"}, {U"jne", U"ja nii edasi"}, {U"jpt", U"ja paljud teised"},
      {U"jr", U"juunior"}, {U"Jr", U"juunior"}, {U"jsk", U"jaoskond"},
      {U"jt", U"ja teised"}, {U"jun", U"juunior"}, {U"jv", U"järv"},
      {U"k.a", U"kaasa arvatud"}, {U"kcal", U"kilokalor"}, {U"kd", U"köide"},
      {U"kg", U"kilogramm"}, {U"kk", U"keskkool"}, {U"kl", U"kell"},
      {U"klh", U"kolhoos"}, {U"km", U"kilomeeter"}, {U"KM", U"KM"},
      {U"km/h", U"kilomeetrit tunnis"}, {U"km²", U"ruutkilomeeter"},
      {U"kod", U"kodanik"}, {U"kpl", U"kauplus"}, {U"kr", U"kroon"},
      {U"krt", U"korter"}, {U"kt", U"kohusetäitja"}, {U"kv", U"kvartal"},
      {U"lg", U"lõige"}, {U"lk", U"lehekülg"}, {U"LK", U"looduskaitse"},
      {U"lp", U"lugupeetud"}, {U"LP", U"LP"}, {U"lüh", U"lühend"},
      {U"m.a.j", U"meie ajaarvamise järgi"}, {U"m/s", U"meetrit sekundis"},
      {U"mbar", U"millibaar"}, {U"mg", U"milligramm"}, {U"mh", U"muu hulgas"},
      {U"milj", U"miljon"}, {U"ml", U"milliliiter"}, {U"mld", U"miljard"},
      {U"mln", U"miljon"}, {U"mm", U"millimeeter"}, {U"MM", U"MM"},
      {U"mnt", U"maantee"}, {U"m²", U"ruutmeeter"}, {U"m³", U"kuupmeeter"},
      {U"Mr", U"mister"}, {U"Ms", U"miss"}, {U"Mrs", U"missis"},
      {U"n-ö", U"nii-öelda"}, {U"nim", U"nimeline"}, {U"nn", U"niinimetatud"},
      {U"nov", U"november"}, {U"nr", U"number"}, {U"nt", U"näiteks"},
      {U"NT", U"NT"}, {U"okt", U"oktoober"}, {U"p.o", U"peab olema"},
      {U"pKr", U"pärast Kristuse sündi"}, {U"pa", U"poolaasta"},
      {U"pk", U"postkast"}, {U"pms", U"peamiselt"}, {U"pr", U"proua"},
      {U"prl", U"preili"}, {U"prof", U"professor"}, {U"ps", U"poolsaar"},
      {U"PS", U"PS"}, {U"pst", U"puiestee"}, {U"ptk", U"peatükk"},
      {U"raj", U"rajoon"}, {U"rbl", U"rubla"}, {U"reg-nr", U"registreerimisnumber"},
      {U"rg-kood", U"registrikood"}, {U"rmtk", U"raamatukogu"},
      {U"rmtp", U"raamatupidamine"}, {U"rtj", U"raudteejaam"},
      {U"s.a", U"sel aastal"}, {U"s.o", U"see on"}, {U"s.t", U"see tähendab"},
      {U"saj", U"sajand"}, {U"sealh", U"sealhulgas"}, {U"seals", U"sealsamas"},
      {U"sen", U"seenior"}, {U"sept", U"september"}, {U"sh", U"sealhulgas"},
      {U"skp", U"selle kuu päeval"}, {U"SKP", U"SKP"},
      {U"sl", U"supilusikatäis"}, {U"sm", U"seltsimees"}, {U"SM", U"SM"},
      {U"snd", U"sündinud"}, {U"spl", U"supilusikatäis"}, {U"srn", U"surnud"},
      {U"stj", U"saatja"}, {U"surn", U"surnud"}, {U"sü", U"säilitusüksus"},
      {U"sünd", U"sündinud"}, {U"tehn", U"tehniline"}, {U"tel", U"telefon"},
      {U"tk", U"tükk"}, {U"tl", U"teelusikatäis"}, {U"tlk", U"tõlkija"},
      {U"tn", U"tänav"}, {U"tv", U"televisioon"}, {U"u", U"umbes"},
      {U"ukj", U"uue, Gregoriuse kalendri järgi"}, {U"v.a", U"välja arvatud"},
      {U"veebr", U"veebruar"}, {U"vkj", U"vana, Juliuse kalendri järgi"},
      {U"vm", U"või muud"}, {U"vms", U"või muud sellist"}, {U"vrd", U"võrdle"},
      {U"vt", U"vaata"}, {U"õa", U"õppeaasta"}, {U"õp", U"õpetaja"},
      {U"õpil", U"õpilane"}, {U"V", U"volt"}, {U"W", U"vatt"},
      {U"kW", U"kilovatt"}, {U"kWh", U"kilovatttund"}, {U"kHz", U"kiloherts"},
      {U"MHz", U"megaherts"}, {U"μg", U"mikrogramm"}};
  return m;
}
bool IsAbbreviation(const U32 &s) { return Abbreviations().count(s) > 0; }

const std::vector<U32> kPronounceableAcronyms = {
    U"ABBA", U"AIDS", U"ALDE", U"API",  U"ARK",   U"ATKO", U"BAFTA", U"BENU",
    U"CERN", U"CRISPR", U"COVID", U"DARPA", U"EFTA", U"EKA", U"EKI", U"EKRE",
    U"EKSA", U"EMO",  U"EMOR", U"ERM",  U"ERSO",  U"ESTO", U"ETA",   U"EÜE",
    U"FIDE", U"FIFA", U"FISA", U"GAZ",  U"GITIS", U"IBAN", U"IPA",   U"ISIC",
    U"ISIS", U"ISO",  U"JOKK", U"NASA", U"NATO",  U"PERH", U"PID",   U"PIN",
    U"PRIA", U"RAF",  U"RET",  U"SAAB", U"SALT",  U"SARS", U"SETI",  U"SIG",
    U"SIM",  U"SMIT", U"SORVVO", U"TASS", U"UNESCO", U"VAZ", U"VEB", U"WADA",
    U"WiFi"};

// cardinal_numbers: defaultdict('') with digit-string and int keys.
U32 Cardinal(const U32 &key) {
  static const std::map<U32, U32> m = {
      {U"0", U"null"}, {U"1", U"üks"},   {U"2", U"kaks"},    {U"3", U"kolm"},
      {U"4", U"neli"}, {U"5", U"viis"},  {U"6", U"kuus"},    {U"7", U"seitse"},
      {U"8", U"kaheksa"}, {U"9", U"üheksa"}, {U",", U"koma"}};
  auto it = m.find(key);
  return it == m.end() ? U32() : it->second;
}
U32 Cardinal(char32_t c) { return Cardinal(U32(1, c)); }
U32 CardinalGroup(long n) {
  static const char32_t *names[] = {U"tuhat",    U"miljon",     U"miljard",
                                    U"triljon",  U"kvadriljon", U"kvintiljon",
                                    U"sekstiljon", U"septiljon"};
  return (n >= 2 && n <= 9) ? U32(names[n - 2]) : U32();
}

U32 Ordinal(const U32 &key) {
  static const std::map<U32, U32> m = {
      {U"üks", U"esimene"},   {U"kaks", U"teine"},     {U"kolm", U"kolmas"},
      {U"neli", U"neljas"},   {U"viis", U"viies"},     {U"kuus", U"kuues"},
      {U"seitse", U"seitsmes"}, {U"kaheksa", U"kaheksas"},
      {U"üheksa", U"üheksas"}, {U"kümme", U"kümnes"},  {U"kümmend", U"kümnes"},
      {U"teist", U"teistkümnes"}, {U"sada", U"sajas"}, {U"tuhat", U"tuhandes"},
      {U"miljon", U"miljones"}, {U"miljard", U"miljardes"},
      {U"triljon", U"triljones"}, {U"kvadriljon", U"kvadriljones"},
      {U"kvintiljon", U"kvintiljones"}, {U"sekstiljon", U"sekstiljones"},
      {U"septiljon", U"septiljones"}};
  auto it = m.find(key);
  return it == m.end() ? U32() : it->second;
}

long Roman(char32_t c) {
  switch (c) {
    case 'I': return 1;
    case 'V': return 5;
    case 'X': return 10;
    case 'L': return 50;
    case 'C': return 100;
    case 'D': return 500;
    case 'M': return 1000;
    default: return 0;
  }
}

U32 Alphabet(const U32 &key) {
  static const std::map<U32, U32> m = {
      {U"A", U"aa"},  {U"B", U"bee"},  {U"C", U"tsee"}, {U"D", U"dee"},
      {U"E", U"ee"},  {U"F", U"eff"},  {U"G", U"gee"},  {U"H", U"haa"},
      {U"I", U"ii"},  {U"J", U"jott"}, {U"K", U"kaa"},  {U"L", U"ell"},
      {U"M", U"emm"}, {U"N", U"enn"},  {U"O", U"oo"},   {U"P", U"pee"},
      {U"Q", U"kuu"}, {U"R", U"err"},  {U"S", U"ess"},  {U"Š", U"šaa"},
      {U"Z", U"zett"}, {U"Ž", U"žee"}, {U"T", U"tee"},  {U"U", U"uu"},
      {U"V", U"vee"}, {U"W", U"kaksisvee"}, {U"Õ", U"õõ"}, {U"Ä", U"ää"},
      {U"Ö", U"öö"},  {U"Ü", U"üü"},   {U"X", U"iks"},  {U"Y", U"igrek"}};
  auto it = m.find(key);
  return it == m.end() ? U32() : it->second;
}

// Ordered: pre_process() builds an alternation from the keys.
const std::vector<std::pair<U32, U32>> kSpecialNames = {
    {U"DigiDoc", U"Digi-Dokk"},     {U"DigiDoc3", U"Digi-Dokk-3"},
    {U"DigiDoc4", U"Digi-Dokk-4"},  {U"EstEID", U"Est - E - I - D"},
    {U"eID", U"E - I - D"},         {U"TartuNLP", U"Tartu - N - L - P"}};

const std::unordered_map<U32, U32> &Names() {
  static const auto m = [] {
    std::unordered_map<U32, U32> t;
    for (auto &row : data::Rows(data::Names(), 2)) t[row[0]] = row[1];
    return t;
  }();
  return m;
}

// ---------------------------------------------------------------------------
// utils.py
// ---------------------------------------------------------------------------
#define EST_UP U"A-ZÄÖÜÕŽŠ"
#define EST_LO U"a-zäöüõšž"

U32 SimplifyUnicode(U32 s) {
  s = py::Replace(py::Replace(s, U"Ð", U"D"), U"Þ", U"Th");
  s = py::Replace(py::Replace(s, U"ð", U"d"), U"þ", U"th");
  s = py::Replace(py::Replace(s, U"ø", U"ö"), U"Ø", U"Ö");
  s = py::Replace(py::Replace(s, U"ß", U"ss"), U"ẞ", U"Ss");
  s = PySub(U"S(c|C)(h|H)", U"Š", s);
  s = PySub(U"sch", U"š", s);
  s = PySub(U"[ĆČ]", U"Tš", s);
  s = PySub(U"[ćč]", U"tš", s);
  s = PySub(U"[^" EST_UP EST_LO U" ,]+",
            [](const Match &m) { return py::StripCombining(m.Group(0)); }, s);
  return s;
}

U32 HyphenPhoneNumber(const Match &m) {
  const U32 num_start = py::JoinChars(m.Group(2), U"-");
  const U32 num_end = py::JoinChars(py::Replace(m.Group(3), U" ", U""), U"-");
  if (m.Matched(1) && !m.Group(1).empty()) {
    const U32 country = m.Group(1);
    return U"+ " + py::JoinChars(country.substr(1), U"-") + U"-" + num_start +
           U"-" + num_end;
  }
  return num_start + U"-" + num_end;
}

U32 RestoreDots(const U32 &text_string, const U32 &text_lemma) {
  U32 restored;
  size_t j = 0;
  for (char32_t letter : text_string) {
    if (j < text_lemma.size() && letter == text_lemma[j]) {
      restored.push_back(letter);
      ++j;
    } else if (letter == '.') {
      restored.push_back('.');
    } else {
      if (j < text_lemma.size()) restored += text_lemma.substr(j);
      break;
    }
  }
  return restored;
}

// The parts of a Text object tts_preprocess_et reads (and writes).
struct TextView {
  est::Text *a;
  size_t size() const { return a->words.size(); }
  const est::Word &w(size_t i) const { return a->words.at(i); }
  const U32 &text() const { return a->text; }
  const U32 &word_text(size_t i) const { return w(i).text; }
  U32 &lemma(size_t i) { return a->words.at(i).morph.at(0).lemma; }
  const U32 &lemma_c(size_t i) const { return w(i).morph.at(0).lemma; }
  const U32 &pos(size_t i) const { return w(i).morph.at(0).partofspeech; }
  const U32 &form(size_t i) const { return w(i).morph.at(0).form; }
  long start(size_t i) const { return w(i).span.start; }
  long end(size_t i) const { return w(i).span.end; }
};

std::optional<U32> TagMisc(const U32 &text_string, U32 &text_lemma, size_t index,
                           size_t last_index, TextView &t, const U32 &postag) {
  if (IsAbbreviation(text_string) && py::Lower(text_string) == text_lemma) {
    text_lemma = t.lemma(index) = text_string;
  } else if ((index == 0 || (index > 0 && t.word_text(index - 1) == U"\"")) &&
             py::IsTitle(text_lemma)) {
    text_lemma = t.lemma(index) = py::Lower(text_lemma);
  }
  const U32 stripped = py::RStrip(text_lemma, U".");
  if (IsAudible(text_lemma) || IsAbbreviation(stripped)) {
    if (!Has(kConnecting, text_lemma)) {
      text_lemma = t.lemma(index) = stripped;
      return U32(U"M");
    } else if (0 < index && index < last_index) {
      bool applicable = true;
      if (text_lemma == U":" || text_lemma == U"-") {
        const long c = t.start(index);
        if (!(py::At(t.text(), c - 1) == ' ' && py::At(t.text(), c + 1) == ' '))
          applicable = false;
      }
      if (applicable && In(t.pos(index - 1), {U"N", U"O"}) &&
          In(t.pos(index + 1), {U"N", U"O"}))
        return U32(U"M");
    }
  } else if (In(postag, {U"Y", U"A"}) && PyMatch(U"^\\d+-?\\w*ne$", text_lemma)) {
    return U32(U"A");
  } else if (postag == U"Y" && PySearch(U"\\d+-?\\w?$", text_lemma)) {
    return U32(U"K");
  }
  return std::nullopt;
}

std::optional<U32> TagNumbers(const U32 &text_string, const U32 &postag,
                              bool is_last) {
  if (PySearch(U"\\d+\\-?[a]$", text_string)) return text_string;
  if (PySearch(U"^\\d+\\/\\d+\\/\\d+$", text_string)) return text_string;
  if (PySearch(U"\\d+", text_string)) {
    if ((postag == U"O" && !py::Contains(text_string, U".") &&
         !PySearch(U"\\d+-?nd", text_string)) ||
        (postag == U"O" && is_last))
      return U32(U"N");
    return postag;
  }
  return std::nullopt;
}

std::optional<U32> TagRomanNumbers(const U32 &lemma, const U32 &prev_word) {
  if (PyMatch(U"^(C|CD|CV|DI|ID|DC|DIV|L|M|MI|MM|XL|XXL|XXX)$", lemma))
    return std::nullopt;
  if (PySearch(U"[\\d&]$", prev_word)) return U32(U"M");
  if (lemma == U"C" && prev_word == U"°") return U32(U"M");
  return U32(U"O");
}

std::vector<U32> ConvertDigitBlock(const U32 &number_in) {
  const U32 number = py::LStrip(number_in, U"0");
  std::vector<U32> out;
  if (number.size() == 3) {
    out.push_back(Cardinal(number[0]) + U"sada");
    auto rest = ConvertDigitBlock(number.substr(1));
    out.insert(out.end(), rest.begin(), rest.end());
  } else if (number.size() == 2) {
    if (number[0] == '1') {
      out.push_back(number[1] == '0' ? U32(U"kümme") : Cardinal(number[1]) + U"teist");
    } else {
      out.push_back(Cardinal(number[0]) + U"kümmend");
      auto rest = ConvertDigitBlock(number.substr(1));
      out.insert(out.end(), rest.begin(), rest.end());
    }
  } else if (number.size() == 1) {
    out.push_back(Cardinal(number[0]));
  }
  return out;
}

U32 ConvertNumber(const U32 &number, bool sg_nominative) {
  std::vector<U32> out;
  const U32 spaced = PySub(U",", U" koma ", number);
  for (const U32 &element : Py(U"[ .:-]+").Split(spaced)) {
    if (PyMatch(U"\\d+", element)) {
      if (PyMatch(U"^0+", element) || element.size() > 27) {
        for (char32_t c : element) out.push_back(Cardinal(c));
      } else {
        std::vector<U32> blocks;
        long index = static_cast<long>(element.size());
        while (index >= 3) {
          blocks.insert(blocks.begin(), element.substr(index - 3, 3));
          index -= 3;
        }
        if (index > 0) blocks.insert(blocks.begin(), element.substr(0, index));
        std::vector<U32> words;
        for (size_t i = 0; i < blocks.size(); ++i) {
          if (blocks[i] == U"000") continue;
          const long remaining = static_cast<long>(blocks.size() - i);
          U32 group_text = CardinalGroup(remaining);
          std::vector<U32> conv = ConvertDigitBlock(blocks[i]);
          words.insert(words.end(), conv.begin(), conv.end());
          if (sg_nominative && remaining >= 3 &&
              !(conv.size() == 1 && conv[0] == U"üks"))
            group_text += U"it";
          if (remaining > 1) words.push_back(group_text);
        }
        if (words.empty()) throw PyError("IndexError: list index out of range");
        if (words[0] == U"üks" && words.size() > 1)
          words.erase(words.begin());
        else if (words[0] == U"ükssada")
          words[0] = U"sada";
        out.insert(out.end(), words.begin(), words.end());
      }
    } else if (!element.empty()) {
      out.push_back(element);
    }
  }
  return py::Join(out, U" ");
}

long RomanToInteger(U32 roman) {
  if (PySearch(U"I{4}|X{4}|C{4}", roman)) return 0;
  if (PySearch(U"V{2}|L{2}|D{2}", roman)) return 0;
  roman = py::Replace(py::Replace(roman, U"IV", U"IIII"), U"IX", U"VIIII");
  roman = py::Replace(py::Replace(roman, U"XL", U"XXXX"), U"XC", U"LXXXX");
  roman = py::Replace(py::Replace(roman, U"CD", U"CCCC"), U"CM", U"DCCCC");
  if (PySearch(U"I{5}|X{5}|C{5}", roman)) return 0;
  long maxorder = 1000, value = 0;
  for (char32_t c : roman) {
    const long i = Roman(c);
    if (i > maxorder) return 0;
    maxorder = i;
    value += i;
  }
  return value;
}

class Converter {
 public:
  Converter(MorphSession &m) : morph_(m) {}

  // synthesizer.synthesize(lemma, form): EstNLTK strips both arguments.
  std::vector<U32> Synth(const U32 &lemma, const U32 &form) {
    std::vector<U32> out;
    for (const std::string &s :
         morph_.Synthesize(ToUtf8(py::Strip(lemma)), ToUtf8(py::Strip(form)), "",
                           "", true))
      out.push_back(FromUtf8(s));
    return out;
  }

  std::vector<U32> MakeOrdinal(const U32 &number_as_string) {
    std::vector<U32> parts = py::Split(number_as_string);
    if (parts.empty()) throw PyError("IndexError: list index out of range");
    std::vector<U32> ord(parts.begin(), parts.end() - 1);
    const U32 final_part = parts.back();
    U32 special;
    if (py::EndsWith(final_part, U"teist"))
      special = U"teist";
    else if (py::EndsWith(final_part, U"kümmend"))
      special = U"kümmend";
    else if (py::EndsWith(final_part, U"sada") && final_part != U"sada")
      special = U"sada";
    if (!special.empty()) {
      const U32 before = final_part.substr(0, final_part.find(special));
      std::vector<U32> s = Synth(before, U"sg g");
      if (!s.empty())
        ord.push_back(s[0] + Ordinal(special));
      else
        ord.clear();
    } else {
      ord.push_back(Ordinal(parts.back()));
    }
    return ord.empty() ? parts : ord;
  }

  U32 Inflect(const U32 &original, const U32 &own_case, const U32 &next_case,
              bool ordinal) {
    std::vector<U32> parts =
        ordinal ? MakeOrdinal(original) : py::Split(py::Strip(original), U" ");
    bool is_next = false;
    U32 kase;
    if (!In(own_case, {U"", U"?"})) {
      kase = own_case;
    } else {
      kase = next_case;
      is_next = true;
    }
    std::vector<U32> inflected;
    const U32 head_case =
        ((kase == U"sg p" || kase == U"sg n") && !ordinal) ? kase : U32(U"sg g");
    for (size_t i = 0; i + 1 < parts.size(); ++i) {
      std::vector<U32> s = Synth(parts[i], head_case);
      if (s.empty()) return original;
      inflected.push_back(s[0]);
    }
    const std::vector<U32> cs = py::Split(kase, U" ");
    if (cs.size() > 1 && In(cs[1], {U"ter", U"es", U"ab", U"kom"}) && is_next) {
      std::vector<U32> s = Synth(parts.back(), cs[0] + U" g");
      if (s.empty()) return original;
      inflected.push_back(s[0]);
    } else {
      std::vector<U32> s = Synth(parts.back(), kase);
      if (s.empty()) return original;
      inflected.push_back(PySub(U"-essu", U"-essi", s[0]));
    }
    return py::Join(inflected, U" ");
  }

  U32 InflectAQuantifiable(const U32 &prev_lemma, const U32 &lemma,
                           const U32 &own_case, bool ordinal) {
    U32 as_string;
    auto a = AudibleSymbols().find(lemma);
    auto b = Abbreviations().find(lemma);
    if (a != AudibleSymbols().end())
      as_string = a->second;
    else if (b != Abbreviations().end())
      as_string = b->second;
    else
      as_string = lemma;
    if (!In(own_case, {U"", U"?", U"sg n"}))
      as_string = Inflect(as_string, own_case, U"", ordinal);
    else if (prev_lemma != U"üks" && prev_lemma != U"1")
      as_string = Inflect(as_string, U"sg p", U"", ordinal);
    return as_string;
  }

  U32 GetString(TextView &t, size_t index, U32 tag) {
    bool ordinal = false;
    U32 ending_lemma, beginning_lemma;
    U32 lemma = t.lemma_c(index);
    Match m;
    if (tag == U"O" && PyMatch(U"^[IVXLCDM]+-?\\w*$", lemma)) {
      ordinal = true;
      if (Py(U"-?[a-z]+$").Search(lemma, &m)) {
        ending_lemma = m.Group(0);
        lemma = lemma.substr(0, lemma.size() - ending_lemma.size());
        ending_lemma = py::Strip(ending_lemma, U"-");
      }
      const long as_arabic = RomanToInteger(lemma);
      if (as_arabic != 0) {
        lemma = py::IntToStr(as_arabic);
      } else {
        ordinal = false;
        tag = U"M";
      }
    }
    U32 own_case = t.form(index);
    U32 next_case;
    std::optional<U32> current_case;  // Python local that may be unbound
    bool is_adj_phrase = false;
    const size_t n = t.size();
    if (In(own_case, {U"", U"?"})) {
      bool is_list = false, is_span = false;
      if (index + 2 < n) {
        if (PyMatch(U"(((\\d+\\.?)|([IVXLCDM]+-?\\w*)),?\\s)+(ja|või|ja/või|ning|ega|kui)\\s((\\d)|([IVXLCDM]+))",
                    py::SliceFrom(t.text(), t.start(index))))
          is_list = true;
        if (PyMatch(U"^(\\.?([–\\-]))|kuni$", t.word_text(index + 1)) &&
            In(t.pos(index + 2), {U"N", U"O"}))
          is_span = true;
        if (is_list || is_span) {
          if (is_span && tag == U"N" && t.pos(index + 2) == U"O" &&
              index + 2 != n - 1)
            tag = U"O";
          for (size_t k = index + 1; k < n; ++k) {
            current_case = t.form(k);
            if (PyMatch(U"(sg|pl)\\s\\w+", *current_case)) {
              if (is_span && In(*current_case, {U"sg ter", U"pl ter"}))
                next_case = py::Split(*current_case)[0] + U" el";
              else
                next_case = *current_case;
              break;
            } else if (py::Contains(U".)\";']", t.word_text(k))) {
              break;  // quirk: substring test
            }
          }
        }
      }
      if (In(next_case, {U"", U"?"})) {
        if (index > 0) {
          const U32 &prev_lemma = t.lemma_c(index - 1);
          if (Has(kGenitivePrepositions, prev_lemma)) {
            own_case = next_case = U"sg g";
          } else if (Has(kNominativePreceding, prev_lemma)) {
            own_case = next_case = U"sg n";
          }
        }
        if ((index + 1 < n && Has(kGenitivePostpositions, t.lemma_c(index + 1))) ||
            (index > 1 && Has(kGenitivePrepositions, t.lemma_c(index - 2))) ||
            (index + 2 < n && Has(kGenitivePostpositions, t.lemma_c(index + 2)))) {
          own_case = next_case = U"sg g";
        }
      }
      if (In(next_case, {U"", U"?"}) && index + 1 < n) {
        long distance = 1;
        for (size_t k = index + 1; k < n; ++k) {
          current_case = t.form(k);
          if (PyMatch(U"(sg|pl)\\s\\w+", *current_case)) {
            if (tag != U"O" && t.pos(k) == U"A" && py::EndsWith(t.lemma_c(k), U"ne")) {
              next_case = t.form(k);
              is_adj_phrase = true;
              break;
            } else if (distance == 1) {
              next_case = *current_case;
              break;
            }
          } else if (!In(*current_case, {U"", U"?"})) {
            break;
          }
          ++distance;
          if (distance > 3) break;
        }
      }
      if (In(next_case, {U"", U"?"})) own_case = U"sg n";
    }
    if (tag != U"O" && next_case == U"sg p") own_case = U"sg n";

    U32 as_string = lemma;
    if (In(tag, {U"N", U"O", U"A", U"K"})) {
      if (Py(U"[^\\d.:,]+$").Search(lemma, &m)) {
        ending_lemma = m.Group(0);
        lemma = lemma.substr(0, lemma.size() - ending_lemma.size());
        if (ending_lemma.size() > 1) ending_lemma = py::Strip(ending_lemma, U"-");
        if (ending_lemma == U"ne") tag = U"A";
      }
      if (Py(U"^[^\\d.:,]+").Search(lemma, &m)) {
        beginning_lemma = m.Group(0);
        lemma = lemma.substr(beginning_lemma.size());
        if (beginning_lemma.size() > 1)
          beginning_lemma = py::Strip(beginning_lemma, U"-");
      }
      const bool is_sg_nom =
          tag != U"O" && (own_case == U"sg n" || next_case == U"sg n");
      as_string = ConvertNumber(lemma, is_sg_nom);
    } else if (tag == U"M") {
      auto a = AudibleSymbols().find(lemma);
      auto b = Abbreviations().find(lemma);
      if (a != AudibleSymbols().end()) {
        as_string = a->second;
      } else if (b != Abbreviations().end()) {
        if (lemma == U"u" && !current_case)
          throw PyError("UnboundLocalError: current_case");
        if (!(lemma == U"u" && *current_case == U"?")) as_string = b->second;
      }
    }
    if (tag == U"O") ordinal = true;

    bool inflected = false;
    if (!beginning_lemma.empty() || !ending_lemma.empty()) {
      if (!ending_lemma.empty()) {
        U32 ending;
        if (tag == U"A") {
          as_string = Inflect(as_string, U"sg g", next_case, ordinal);
          Match em;
          if (!Py(U"[^\\d.:,]+$").Search(t.word_text(index), &em))
            throw PyError("AttributeError: 'NoneType' object has no attribute 'group'");
          ending = py::Strip(em.Group(0), U"-");
        } else {
          if (!In(own_case, {U"", U"?"})) {
            const std::vector<U32> oc = py::Split(own_case, U" ");
            if (oc.size() > 1 && In(oc[1], {U"ter", U"es", U"ab", U"kom"}))
              as_string = Inflect(as_string, oc[0] + U" g", next_case, ordinal);
            else
              as_string = Inflect(as_string, own_case, next_case, ordinal);
            inflected = true;
          } else if (!IsUnit(ending_lemma) || is_adj_phrase) {
            as_string = Inflect(as_string, own_case, next_case, ordinal);
            inflected = true;
          }
          if (tag == U"K") {
            ending = ending_lemma;
          } else if (IsUnit(ending_lemma)) {
            ending = is_adj_phrase
                         ? InflectAQuantifiable(lemma, ending_lemma, next_case, ordinal)
                         : InflectAQuantifiable(lemma, ending_lemma, own_case, ordinal);
          } else {
            ending = Inflect(ending_lemma, own_case, next_case, ordinal);
          }
        }
        if (tag == U"A" &&
            (py::Split(as_string, U" ").size() == 1 || ending == U"ne"))
          as_string += ending;
        else
          as_string += U" " + ending;
      }
      if (!beginning_lemma.empty()) {
        U32 beginning;
        if (!inflected) as_string = Inflect(as_string, own_case, next_case, ordinal);
        if (tag == U"K") {
          beginning = beginning_lemma;
        } else if (IsAudible(beginning_lemma)) {
          if (beginning_lemma == U"-") {
            const long loc = t.start(index);
            if (loc == 0 ||
                (loc > 0 && In(py::At(t.text(), loc - 1), {U' ', U'(', U'"'})))
              beginning = U"miinus";
          } else {
            beginning = AudibleSymbols().at(beginning_lemma);
          }
        } else {
          beginning = beginning_lemma;
        }
        as_string = beginning + U" " + as_string;
      }
    } else if (tag == U"M" && In(own_case, {U"", U"?", U"sg n"})) {
      if (IsUnit(lemma)) {
        if (index > 0) {
          const U32 &prev_postag = t.pos(index - 1);
          const U32 &prev_lemma = t.lemma_c(index - 1);
          if (In(prev_postag, {U"N", U"O"})) {
            if (is_adj_phrase) own_case = U"sg g";
            as_string = InflectAQuantifiable(prev_lemma, lemma, own_case, ordinal);
          } else if (prev_lemma == U"/") {
            own_case = U"sg g";
            as_string =
                InflectAQuantifiable(prev_lemma, lemma, own_case, ordinal) + U" kohta";
          }
        }
      } else {
        return as_string;
      }
    } else {
      as_string = Inflect(as_string, own_case, next_case, ordinal);
    }
    return as_string;
  }

  // utils.pronounce_names()
  U32 PronounceNames(U32 sentence) {
    std::vector<U32> words = py::Split(sentence);
    if (words.empty()) return sentence;
    std::vector<std::string> w8;
    for (const U32 &w : words) w8.push_back(ToUtf8(w));
    const auto &names = Names();
    for (const WordAnalysis &wa : morph_.Analyze(w8, true, true, true)) {
      if (wa.analysis.empty()) throw PyError("IndexError: list index out of range");
      const U32 lemma = py::Replace(FromUtf8(wa.analysis[0].lemma), U"’", U"'");
      auto it = names.find(lemma);
      if (it != names.end() && !it->second.empty())
        sentence = py::Replace(sentence, lemma, py::Replace(it->second, U"'", U""));
    }
    return sentence;
  }

 private:
  MorphSession &morph_;
};

// utils.normalize_phrase()
U32 NormalizePhrase(U32 phrase) {
  if (!PySearch(U"[" EST_UP U"]{2}|[" EST_LO U"][" EST_UP U"]([^" EST_LO
                U"]|$)|(^|[^" EST_UP EST_LO U"])[" EST_UP EST_LO U"]([^" EST_UP
                EST_LO U"]|$)",
                phrase))
    return phrase;
  phrase = PySub(U"(?<![" EST_UP U"])([" EST_UP U"]{3,})(?![" EST_UP U"])",
                 [](const Match &m) {
                   const U32 seq = m.Group(0);
                   return Has(kPronounceableAcronyms, seq) ? py::Capitalize(seq)
                                                           : seq;
                 },
                 phrase);
  // not re.match('[^A-ZÄÖÜÕŽŠa-zäöüõšž]', c)
  auto is_letter = [](char32_t c) {
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
           U32(U"ÄÖÜÕŽŠäöüõšž").find(c) != U32::npos;
  };
  U32 pron;
  const size_t n = phrase.size();
  for (size_t i = 0; i < n; ++i) {
    const char32_t letter = phrase[i];
    const char32_t previous = (i == 0 || !is_letter(phrase[i - 1])) ? U' ' : phrase[i - 1];
    const char32_t upcoming = (i + 1 == n || !is_letter(phrase[i + 1])) ? U' ' : phrase[i + 1];
    if ((py::IsUpper(letter) && !(previous == ' ' && py::IsLower(upcoming))) ||
        (py::IsLower(letter) && previous == ' ' && upcoming == ' ')) {
      // re.search('[letters]$', pronunciation); `$` also matches before a
      // final newline.
      bool ends_with_letter = false;
      if (!pron.empty()) {
        if (is_letter(pron.back()))
          ends_with_letter = true;
        else if (pron.back() == '\n' && pron.size() > 1 &&
                 is_letter(pron[pron.size() - 2]))
          ends_with_letter = true;
      }
      if (ends_with_letter) pron.push_back('-');
      pron += Alphabet(py::Upper(U32(1, letter)));
    } else {
      pron.push_back(letter);
    }
  }
  return pron;
}

U32 SpellIfNeeded(const Match &m) {
  const U32 seq = m.Group(0);
  if (PySearch(U"[AEIOUÕÄÖÜaeiouõäöü]", seq) && seq.size() > 1) return seq;
  if (PyMatch(U"^[MHmh]+$", seq)) return seq;
  U32 pron;
  for (size_t i = 0; i < seq.size(); ++i) {
    pron += Alphabet(py::Upper(U32(1, seq[i])));
    if (i + 1 < seq.size()) pron.push_back('-');
  }
  return pron;
}

U32 ReadNumsIfNeeded(const Match &m) {
  const U32 seq = m.Group(0);
  if (seq.size() > 5) {
    U32 pron;
    for (char32_t c : seq) pron += ConvertNumber(U32(1, c), true) + U" ";
    return pron;
  }
  return ConvertNumber(seq, true);
}

// ---------------------------------------------------------------------------
// convert.py
// ---------------------------------------------------------------------------
using Conversions = std::vector<std::pair<U32, std::vector<size_t>>>;

void AddTag(Conversions &c, const U32 &tag, size_t i) {
  for (auto &p : c)
    if (p.first == tag) {
      p.second.push_back(i);
      return;
    }
  c.push_back({tag, {i}});
}

Conversions FindConversions(TextView &t) {
  Conversions tags;
  const size_t n = t.size();
  for (size_t i = 0; i < n; ++i) {
    const U32 text_string = t.word_text(i);
    U32 text_lemma = t.lemma_c(i);
    const U32 postag = t.pos(i);
    const size_t last_index = n - 1;
    if (py::Count(text_lemma, U".") < py::Count(text_string, U".") &&
        (i < last_index || !IsAudible(text_lemma)))
      text_lemma = t.lemma(i) = RestoreDots(text_string, text_lemma);
    if (IsAudible(U32(1, py::At(text_string, 0))) &&
        !IsAudible(U32(1, py::At(text_lemma, 0))))
      text_lemma = t.lemma(i) = U32(1, text_string[0]) + text_lemma;

    if (In(postag, {U"Z", U"Y", U"J", U"A"})) {
      std::optional<U32> tag = TagMisc(text_string, text_lemma, i, last_index, t, postag);
      if (tag) {
        AddTag(tags, *tag, i);
        continue;
      }
    } else if (In(postag, {U"N", U"O"})) {
      std::optional<U32> tag = TagNumbers(text_string, postag, i == last_index);
      if (tag) {
        if (tag->size() > 1)
          t.lemma(i) = *tag;
        else
          AddTag(tags, *tag, i);
        continue;
      }
    }
    if (In(postag, {U"O", U"Y"}) && PyMatch(U"^[IVXLCDM]+$", text_lemma) &&
        (n == i + 1 || !In(t.pos(i + 1), {U"N", U"O"}))) {
      std::optional<U32> tag =
          TagRomanNumbers(text_lemma, i == 0 ? U32() : t.word_text(i - 1));
      if (tag) AddTag(tags, *tag, i);
      continue;
    } else if (In(postag, {U"Y", U"H"}) && PyMatch(U"^[IVX]+[a-z]?$", text_lemma)) {
      AddTag(tags, U"O", i);
      continue;
    } else if (postag == U"Y") {
      const U32 normalized = NormalizePhrase(text_lemma);
      if (normalized != text_lemma) {
        t.lemma(i) = normalized;
        if (t.form(i) != U"?") AddTag(tags, U"Y", i);
        continue;
      }
    }
    if (PyMatch(U"^\\d+-?[a-zA_ZäöüõÄÖÕÜšžŠŽ]+(ne|line)$", text_lemma))
      AddTag(tags, U"A", i);
  }
  return tags;
}

U32 SentencePartConversion(size_t index, long start, long end, U32 elem,
                           const U32 &text,
                           const std::vector<std::pair<long, long>> &keys) {
  if (start == 0)
    elem = py::Capitalize(elem);
  else if (py::At(text, start - 1) == '"')
    elem = py::Capitalize(elem);
  if (start > 0 && !PyMatch(U"[\\s\\d:;–\\-_(\"]", U32(1, py::At(text, start - 1))))
    elem = U" " + elem;
  if (end != static_cast<long>(text.size()) &&
      !PyMatch(U"[\\s\\d.,:;–\\-_()!?\"]", U32(1, py::At(text, end))))
    elem += U" ";
  if (index + 1 < keys.size()) {
    const long next_start = keys[index + 1].first, next_end = keys[index + 1].second;
    const U32 between = py::Slice(text, end, next_start);
    U32 in_between;
    if (PyMatch(U"^[.\\s]?[\\-:]\\s?$", between))
      in_between = U" ";
    else if (PyMatch(U"^\\s?[.]?–\\s?$", between) || PyMatch(U"^\\s?\\.{3}\\s?$", between))
      in_between = U" kuni ";
    else
      in_between = between;
    if (py::EndsWith(in_between, U"/") && IsUnit(py::Slice(text, next_start, next_end)))
      in_between.pop_back();
    if (index == 0) return py::Slice(text, 0, start) + elem + in_between;
    return elem + in_between;
  }
  if (index == 0) return py::Slice(text, 0, start) + elem + py::SliceFrom(text, end);
  return elem + py::SliceFrom(text, end);
}

U32 ApplyConversions(TextView &t, const Conversions &conv, Converter &cv) {
  std::map<std::pair<long, long>, U32> loc;
  for (const auto &p : conv)
    for (size_t i : p.second) loc[{t.start(i), t.end(i)}] = t.word_text(i);
  for (const auto &p : conv)
    for (size_t i : p.second) loc[{t.start(i), t.end(i)}] = cv.GetString(t, i, p.first);
  std::vector<std::pair<long, long>> keys;
  for (const auto &kv : loc) keys.push_back(kv.first);
  U32 out;
  size_t i = 0;
  for (const auto &kv : loc) {
    out += SentencePartConversion(i, kv.first.first, kv.first.second, kv.second,
                                  t.text(), keys);
    ++i;
  }
  if (py::EndsWith(t.text(), U".") && !py::EndsWith(out, U".")) out += U".";
  return out;
}

U32 PostProcess(U32 s, bool accessibility, Converter &cv) {
  s = PySub(U"www\\.", U" VVV punkt ", s);
  s = PySub(U"\\.ee(?![" EST_UP EST_LO U"])", U" punkt EE", s);
  s = PySub(U"https://", U" HTTPS koolon kaldkriips kaldkriips ", s);
  s = PySub(U"http://", U" HTTP koolon kaldkriips kaldkriips ", s);
  if (accessibility) {
    s = py::Replace(s, U"?", U" küsimärk ");
    s = py::Replace(s, U"!", U" hüüumärk ");
  } else {
    s = PySub(U"\\?([" EST_UP EST_LO U"])", U" küsimärk \\g<1>", s);
  }
  s = PySub(U",(\\.?)$", U"\\g<1>", s);
  s = PySub(U"\\.([" EST_UP EST_LO U"])", U" punkt \\g<1>", s);
  s = PySub(U" ?(\\(|\\[|\\{)", U",\\g<1>", s);
  if (accessibility) {
    s = PySub(U"(\\)|\\]|\\}),? ", U", sulu lõpp,", s);
    s = PySub(U"(\\)|\\]|\\})([.!?]?)$", U", sulu lõpp\\g<2>", s);
  } else {
    s = PySub(U"(\\)|\\]|\\}),? ", U", ", s);
    s = PySub(U"(\\)|\\]|\\})([.!?]?)$", U"\\g<2>", s);
  }
  s = PySub(U" +", U" ", s);
  for (const auto &kv : kLastResort) {
    const U32 esc = re::Escape(kv.first);
    // quirk: the escaped key is also the replacement *template*, so "\(" is
    // inserted as backslash + "("; the backslashes are removed below.
    s = PySub(U" ?" + esc + U" ?", esc, s);
    s = PySub(esc + U"{4,}", U" korduv märk" + kv.second, s);
  }
  {
    U32 out;
    for (char32_t c : s) {
      bool mapped = false;
      for (const auto &kv : kLastResort)
        if (kv.first[0] == c) {
          out += kv.second;
          mapped = true;
          break;
        }
      if (!mapped) out.push_back(c);
    }
    s = py::Replace(out, U"\\", U"");
  }
  s = cv.PronounceNames(s);
  s = PySub(U"[" EST_UP U",\\-]{5,}", [](const Match &m) { return py::Lower(m.Group(0)); }, s);
  s = NormalizePhrase(s);
  s = PySub(U"[" EST_UP EST_LO U"]{2,}", SpellIfNeeded, s);
  s = PySub(U"\\d+", ReadNumsIfNeeded, s);
  return s;
}

}  // namespace

U32 PreProcess(const U32 &sentence_in, bool accessibility) {
  U32 s = PySub(U"(\\d)\\.\\.\\.?(\\d)", U"\\g<1> kuni \\g<2>", sentence_in);
  s = SimplifyUnicode(s);
  s = PySub(U"[a-zA-Z]{2}[0-9]{2}[a-zA-Z0-9]{4}[0-9]{7}([a-zA-Z0-9]?){0,16}",
            [](const Match &m) { return py::JoinChars(m.Group(0), U"-"); }, s);
  {
    U32 alt;
    for (size_t i = 0; i < kSpecialNames.size(); ++i) {
      if (i) alt += U"|";
      alt += re::Escape(kSpecialNames[i].first);
    }
    s = PySub(U"(^| )\\\"?(" + alt + U")((,?\\\"? |\\.\\\"?)|$)",
              [](const Match &m) {
                const U32 key = m.Group(2);
                U32 value;
                for (const auto &kv : kSpecialNames)
                  if (kv.first == key) value = kv.second;
                return py::Replace(m.Group(0), key, value);
              },
              s);
  }
  s = PySub(U"[" EST_UP U"][" EST_UP U"]+(?=[" EST_LO U"]+)",
            [](const Match &m) { return py::JoinChars(m.Group(0), U"-"); }, s);
  s = PySub(U"(([" EST_UP EST_LO U"]+\\d|\\d+[" EST_UP EST_LO U"])[" EST_UP EST_LO
            U"0-9]*)",
            [](const Match &m) {
              const U32 g = m.Group(0);
              return g.size() >= 5 ? py::JoinChars(g, U", ") + U"," : g;
            },
            s);
  s = PySub(U"(\\d)([" EST_UP EST_LO U"])", U"\\g<1>-\\g<2>", s);
  s = PySub(U"([" EST_UP EST_LO U"])(\\d)", U"\\g<1>-\\g<2>", s);
  s = PySub(U"([" EST_LO U"])([" EST_UP U"][" EST_LO U"]*)",
            [](const Match &m) {
              return IsAbbreviation(m.Group(0)) ? m.Group(0)
                                                : m.Group(1) + U"-" + m.Group(2);
            },
            s);
  s = PySub(U"(\\+\\d{3})? (\\d{3}) (\\d{4,5}|(\\d{2} \\d{2}))", HyphenPhoneNumber, s);
  // Deliberate change from tts_preprocess_et 1.1.0: join every group of a
  // space-grouped number. Upstream's single pass joins only the first pair,
  // so "1 374 687" became "1374 687" and was read as two numbers.
  s = PySub(U"(?<![0-9\\-])([0-9]{1,3})((?: [0-9]{3})+)(?!\\d)",
            [](const Match &m) { return m.Group(1) + py::Replace(m.Group(2), U" ", U""); },
            s);
  s = PySub(U"(\\d) (\\d)", U"\\g<1>-\\g<2>", s);
  if (accessibility) {
    s = PySub(U"((?<=[^" EST_UP EST_LO U"])|^)( ?)([" EST_UP U"])(?=([^" EST_UP
              EST_LO U"]|$))",
              [](const Match &m) {
                return m.Group(2) + U"suur-täht-" + py::Lower(m.Group(3));
              },
              s);
  }
  return s;
}

U32 PrepareForModel(const U32 &sentence, bool accessibility, MorphSession &morph) {
  using py::Replace;
  // est/prepare_wavs_grids_multi_speaker.py, lines 83-92 (exact code points).
  U32 s = sentence;
  s = Replace(s, U" jr", U" juunior");
  s = Replace(s, U"\u00E6", U"\u00E4");
  s = Replace(s, U"&", U" ja ");
  s = Replace(s, U"*", U" ");
  s = ConvertSentence(s, accessibility, morph);
  s = Replace(s, U"\u2265", U" suurem võrdne ");
  s = Replace(s, U"\u0110", U"D");
  s = Replace(s, U"\u00ED", U"i");
  s = Replace(s, U"\u00E9", U"e");
  s = Replace(s, U"\u00C9", U"E");
  s = Replace(s, U"\u0142", U"l");
  s = Replace(s, U"\u00AD", U"-");
  s = Replace(s, U"-", U" - ");
  s = Replace(s, U"\u2013", U" - ");
  s = Replace(s, U"\u2014", U" - ");
  s = Replace(s, U"\u2212", U" - ");
  s = Replace(s, U"\u2026", U",");
  s = Replace(s, U"(", U"");
  s = Replace(s, U")", U"");
  s = Replace(s, U"[...]", U",");
  s = Replace(s, U"...", U",");
  s = Replace(s, U"\u201E", U"\"");
  s = Replace(s, U"\u201C", U"\"");
  s = Replace(s, U"\u201D", U"\"");
  s = Replace(s, U"\u00AB", U"\"");
  s = Replace(s, U"\u00BB", U"\"");
  s = Replace(s, U", ,", U",");
  s = Replace(s, U",,", U",");
  s = Replace(s, U"\u2019", U"'");
  s = Replace(s, U"[", U" ");
  s = Replace(s, U"]", U" ");
  s = Replace(s, U"\u200B", U"");
  s = Replace(s, U"\uFEFF", U"");
  s = Replace(s, U"\\", U"");
  s = py::Join(py::Split(s), U" ");
  s = Replace(s, U".,", U",");
  s = Replace(s, U",.", U".");
  s = Replace(s, U" ,", U",");
  s = Replace(s, U" .", U".");
  s = Replace(s, U", \"", U",\"");
  s = py::Strip(s);
  s = Replace(s, U"dArc", U"deArc");
  s = Replace(s, U"dHotel", U"deHotel");
  // tensorflow_tts/utils/cleaners.py basic_cleaners()
  s = PySub(U"\\s+", U" ", py::Lower(s));
  // EstProcessor._symbols_to_sequence() keeps only ESTONIAN_SYMBOLS.
  static const U32 kSymbols = U"- !\"',.:;?abcdefghijklmnopqrsštuvwõäöüxyzž";
  U32 out;
  for (char32_t c : s)
    if (kSymbols.find(c) != U32::npos) out.push_back(c);
  return out;
}

U32 ConvertSentence(const U32 &sentence, bool accessibility, MorphSession &morph) {
  U32 s = PreProcess(sentence, accessibility);
  est::Text analysis = est::Analyze(s, morph);
  TextView t{&analysis};
  Converter cv(morph);
  Conversions conv = FindConversions(t);
  if (!conv.empty()) s = ApplyConversions(t, conv, cv);
  return PostProcess(s, accessibility, cv);
}

}  // namespace tts
}  // namespace nk
