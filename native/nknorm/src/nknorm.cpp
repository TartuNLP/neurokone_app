#include "nknorm.h"

#include <cstdlib>
#include <cstring>
#include <exception>
#include <memory>
#include <mutex>
#include <new>
#include <optional>
#include <sstream>
#include <string>
#include <vector>

#include "estnltk.h"
#include "morph.h"
#include "pyre.h"
#include "tts.h"
#include "ustr.h"

// Vabamorf has process-global state, so a process gets exactly one Morph.
// The Flutter UI and the Android TTS service share a process, so nk_open()
// hands out one shared, reference-counted instance (later paths are ignored).
struct nk_normalizer {
  std::unique_ptr<nk::Morph> morph;
  int refs = 0;
};

namespace {

std::mutex g_mu;
nk_normalizer *g_instance = nullptr;

void WriteError(char *err, size_t err_len, const std::string &msg) {
  if (!err || err_len == 0) return;
  const size_t n = msg.size() < err_len - 1 ? msg.size() : err_len - 1;
  std::memcpy(err, msg.data(), n);
  err[n] = '\0';
}

char *Dup(const std::string &s) {
  char *out = static_cast<char *>(std::malloc(s.size() + 1));
  if (!out) return nullptr;
  std::memcpy(out, s.data(), s.size());
  out[s.size()] = '\0';
  return out;
}

void JsonString(std::ostringstream &o, const std::string &s) {
  o << '"';
  for (unsigned char c : s) {
    switch (c) {
      case '"': o << "\\\""; break;
      case '\\': o << "\\\\"; break;
      case '\n': o << "\\n"; break;
      case '\r': o << "\\r"; break;
      case '\t': o << "\\t"; break;
      default:
        if (c < 0x20) {
          static const char *hex = "0123456789abcdef";
          o << "\\u00" << hex[c >> 4] << hex[c & 15];
        } else {
          o << static_cast<char>(c);
        }
    }
  }
  o << '"';
}

std::vector<std::string> SplitLines(const char *s) {
  std::vector<std::string> out;
  std::string cur;
  for (const char *p = s; *p; ++p) {
    if (*p == '\n') {
      if (!cur.empty()) out.push_back(cur);
      cur.clear();
    } else {
      cur.push_back(*p);
    }
  }
  if (!cur.empty()) out.push_back(cur);
  return out;
}

// Joins sentences whose boundary (the next sentence's first word) falls
// inside a "{...}" pair.
std::vector<nk::est::Span> KeepBraces(const nk::U32 &text,
                                      const std::vector<nk::est::Span> &spans) {
  static const nk::re::Regex braces("(?s)\\{(.+?)\\}");
  const std::vector<nk::re::Match> pairs = braces.FindIter(text);
  if (pairs.empty()) return spans;
  std::vector<nk::est::Span> out;
  for (const nk::est::Span &s : spans) {
    bool inside = false;
    for (const nk::re::Match &m : pairs)
      if (m.Start() < s.start && s.start < m.End()) inside = true;
    if (inside && !out.empty())
      out.back().end = s.end;
    else
      out.push_back(s);
  }
  return out;
}

}  // namespace

extern "C" {

const char *nk_version(void) { return "0.3.0"; }

nk_normalizer *nk_open(const char *lexicon_path, const char *disambiguator_path,
                       char *err, size_t err_len) {
  if (!lexicon_path || !disambiguator_path) {
    WriteError(err, err_len, "lexicon paths must not be NULL");
    return nullptr;
  }
  std::lock_guard<std::mutex> lock(g_mu);
  if (g_instance) {
    ++g_instance->refs;
    return g_instance;
  }
  try {
    auto *nk = new nk_normalizer;
    nk->morph.reset(new nk::Morph(lexicon_path, disambiguator_path));
    nk->refs = 1;
    g_instance = nk;
    return nk;
  } catch (const std::exception &e) {
    WriteError(err, err_len, e.what());
  } catch (...) {
    WriteError(err, err_len, "unknown error");
  }
  return nullptr;
}

void nk_close(nk_normalizer *nk) {
  if (!nk) return;
  std::lock_guard<std::mutex> lock(g_mu);
  if (--nk->refs > 0) return;
  if (g_instance == nk) g_instance = nullptr;
  delete nk;
}

char *nk_analyze_json(nk_normalizer *nk, const char *tokens, int disambiguate) {
  if (!nk || !tokens) return nullptr;
  try {
    std::vector<nk::WordAnalysis> words =
        nk->morph->analyze(SplitLines(tokens), disambiguate != 0);
    std::ostringstream o;
    o << '[';
    for (size_t i = 0; i < words.size(); ++i) {
      if (i) o << ", ";
      o << "{\"text\": ";
      JsonString(o, words[i].text);
      o << ", \"analysis\": [";
      for (size_t j = 0; j < words[i].analysis.size(); ++j) {
        const nk::Analysis &a = words[i].analysis[j];
        if (j) o << ", ";
        o << "{\"root\": ";
        JsonString(o, a.root);
        o << ", \"lemma\": ";
        JsonString(o, a.lemma);
        o << ", \"ending\": ";
        JsonString(o, a.ending);
        o << ", \"clitic\": ";
        JsonString(o, a.clitic);
        o << ", \"partofspeech\": ";
        JsonString(o, a.partofspeech);
        o << ", \"form\": ";
        JsonString(o, a.form);
        o << '}';
      }
      o << "]}";
    }
    o << ']';
    return Dup(o.str());
  } catch (...) {
    return nullptr;
  }
}

char *nk_synthesize_json(nk_normalizer *nk, const char *lemma, const char *form,
                         const char *pos, const char *hint) {
  if (!nk || !lemma || !form) return nullptr;
  try {
    std::vector<std::string> words =
        nk->morph->synthesize(lemma, form, pos ? pos : "", hint ? hint : "");
    std::ostringstream o;
    o << '[';
    for (size_t i = 0; i < words.size(); ++i) {
      if (i) o << ", ";
      JsonString(o, words[i]);
    }
    o << ']';
    return Dup(o.str());
  } catch (...) {
    return nullptr;
  }
}

char *nk_normalize(nk_normalizer *nk, const char *sentence, unsigned flags,
                   char *err, size_t err_len) {
  if (!nk || !sentence) {
    WriteError(err, err_len, "nk and sentence must not be NULL");
    return nullptr;
  }
  try {
    const nk::U32 in = nk::FromUtf8(sentence);
    nk::U32 out;
    nk->morph->Session([&](nk::MorphSession &s) {
      const bool acc = (flags & NK_ACCESSIBILITY) != 0;
      out = (flags & NK_MODEL_TEXT) ? nk::tts::PrepareForModel(in, acc, s)
                                    : nk::tts::ConvertSentence(in, acc, s);
    });
    return Dup(nk::ToUtf8(out));
  } catch (const nk::PyError &e) {
    WriteError(err, err_len, std::string("reference raises: ") + e.what());
  } catch (const std::exception &e) {
    WriteError(err, err_len, e.what());
  } catch (...) {
    WriteError(err, err_len, "unknown error");
  }
  return nullptr;
}

char *nk_split(nk_normalizer *nk, const char *text, unsigned flags, size_t *count,
               char *err, size_t err_len) {
  if (count) *count = 0;
  if (!nk || !text) {
    WriteError(err, err_len, "nk and text must not be NULL");
    return nullptr;
  }
  try {
    const nk::U32 in = nk::FromUtf8(text);
    std::vector<nk::est::Span> spans;
    nk->morph->Session([&](nk::MorphSession &s) { spans = nk::est::Sentences(in, s); });
    if (flags & NK_KEEP_BRACES) spans = KeepBraces(in, spans);
    // Sentence i runs to sentence i + 1's first word, so characters outside
    // every word (EstNLTK's tokenizer drops a few after some quotes) stay.
    std::string out;
    const long len = static_cast<long>(in.size());
    for (size_t i = 0; i < spans.size(); ++i) {
      const long a = i == 0 ? 0 : spans[i].start;
      const long b = i + 1 < spans.size() ? spans[i + 1].start : len;
      out += nk::ToUtf8(nk::py::Strip(nk::py::Slice(in, a, b)));
      out.push_back('\0');
    }
    char *buf = static_cast<char *>(std::malloc(out.size() + 1));
    if (!buf) throw std::bad_alloc();
    if (!out.empty()) std::memcpy(buf, out.data(), out.size());
    buf[out.size()] = '\0';
    if (count) *count = spans.size();
    return buf;
  } catch (const nk::PyError &e) {
    WriteError(err, err_len, std::string("reference raises: ") + e.what());
  } catch (const std::exception &e) {
    WriteError(err, err_len, e.what());
  } catch (...) {
    WriteError(err, err_len, "unknown error");
  }
  return nullptr;
}

char *nk_sentences_json(nk_normalizer *nk, const char *text) {
  if (!nk || !text) return nullptr;
  try {
    const nk::U32 in = nk::FromUtf8(text);
    std::vector<nk::est::Span> spans;
    nk->morph->Session([&](nk::MorphSession &s) { spans = nk::est::Sentences(in, s); });
    std::ostringstream o;
    o << '[';
    for (size_t i = 0; i < spans.size(); ++i) {
      if (i) o << ", ";
      o << '[' << spans[i].start << ", " << spans[i].end << ']';
    }
    o << ']';
    return Dup(o.str());
  } catch (...) {
    return nullptr;
  }
}

char *nk_layers_json(nk_normalizer *nk, const char *sentence, unsigned flags) {
  const bool accessibility = (flags & NK_ACCESSIBILITY) != 0;
  if (!nk || !sentence) return nullptr;
  std::ostringstream o;
  auto str = [&](const nk::U32 &s) { JsonString(o, nk::ToUtf8(s)); };
  auto opt = [&](const std::optional<nk::U32> &s) {
    if (s)
      str(*s);
    else
      o << "null";
  };
  try {
    const nk::U32 in = nk::FromUtf8(sentence);
    nk->morph->Session([&](nk::MorphSession &s) {
      const nk::U32 pre = nk::tts::PreProcess(in, accessibility);
      o << "{\"pre\": ";
      str(pre);
      std::string error;
      try {
        nk::est::Text a = nk::est::Analyze(pre, s);
        o << ", \"compound_tokens\": [";
        for (size_t i = 0; i < a.compound_tokens.size(); ++i) {
          const auto &c = a.compound_tokens[i];
          if (i) o << ", ";
          o << "{\"start\": " << c.start() << ", \"end\": " << c.end()
            << ", \"type\": [";
          for (size_t k = 0; k < c.type.size(); ++k) {
            if (k) o << ", ";
            JsonString(o, c.type[k]);
          }
          o << "], \"normalized\": ";
          opt(c.normalized);
          o << "}";
        }
        o << "], \"words\": [";
        for (size_t i = 0; i < a.words.size(); ++i) {
          const auto &w = a.words[i];
          if (i) o << ", ";
          o << "{\"start\": " << w.span.start << ", \"end\": " << w.span.end
            << ", \"text\": ";
          str(w.text);
          o << ", \"normalized\": ";
          opt(w.normalized_form);
          o << ", \"analysis\": [";
          for (size_t k = 0; k < w.morph.size(); ++k) {
            const auto &r = w.morph[k];
            if (k) o << ", ";
            if (r.empty) {
              o << "null";
              continue;
            }
            o << "{\"lemma\": ";
            str(r.lemma);
            o << ", \"root\": ";
            str(r.root);
            o << ", \"ending\": ";
            str(r.ending);
            o << ", \"clitic\": ";
            str(r.clitic);
            o << ", \"form\": ";
            str(r.form);
            o << ", \"partofspeech\": ";
            str(r.partofspeech);
            o << ", \"normalized_text\": ";
            opt(r.normalized_text);
            o << "}";
          }
          o << "]}";
        }
        o << "]";
      } catch (const std::exception &e) {
        error = e.what();
        o << ", \"compound_tokens\": null, \"words\": null";
      }
      o << ", \"out\": ";
      if (error.empty()) {
        try {
          str((flags & NK_MODEL_TEXT) ? nk::tts::PrepareForModel(in, accessibility, s)
                                      : nk::tts::ConvertSentence(in, accessibility, s));
        } catch (const std::exception &e) {
          error = e.what();
          o << "null";
        }
      } else {
        o << "null";
      }
      o << ", \"error\": ";
      if (error.empty())
        o << "null";
      else
        JsonString(o, error);
      o << "}";
    });
    return Dup(o.str());
  } catch (...) {
    return nullptr;
  }
}

void nk_free(char *s) { std::free(s); }

}  // extern "C"
