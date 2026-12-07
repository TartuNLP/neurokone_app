// Port of the part of EstNLTK 1.7.4 that tts_preprocess_et relies on:
// Text(s).tag_layer('morph_analysis') with the default pipeline
//   TokensTagger -> CompoundTokenTagger -> WordTagger -> VabamorfTagger
//   (VabamorfAnalyzer, PostMorphAnalysisTagger, VabamorfDisambiguator,
//    MorphAnalysisReorderer)
// Analyze() treats its input as one sentence: the TTS engines split text
// first with Sentences() (sentences.cpp, EstNLTK's SentenceTokenizer), so
// each call gets one sentence of the reference's own segmentation.
//
// EstNLTK: Apache-2.0 (dual GPL-2.0 OR Apache-2.0); see native/NOTICE.
#pragma once

#include <optional>
#include <string>
#include <vector>

#include "morph.h"
#include "ustr.h"

namespace nk {
namespace est {

struct Span {
  long start = 0;
  long end = 0;
  bool operator==(const Span &o) const { return start == o.start && end == o.end; }
  bool operator<(const Span &o) const {
    return start != o.start ? start < o.start : end < o.end;
  }
};

struct CompoundToken {
  std::vector<Span> base;  // token spans, sorted
  std::vector<std::string> type;
  std::optional<U32> normalized;
  long start() const { return base.front().start; }
  long end() const { return base.back().end; }
};

// One morphological analysis (an annotation of the morph_analysis layer).
// `empty` = every attribute None (word unknown to Vabamorf).
struct MorphRecord {
  bool empty = false;
  std::optional<U32> normalized_text;
  U32 lemma, root, ending, clitic, form, partofspeech;
  bool ignore = false;
};

struct Word {
  Span span;
  U32 text;  // raw text of the span
  std::optional<U32> normalized_form;
  std::vector<MorphRecord> morph;
};

struct Text {
  U32 text;
  std::vector<Span> tokens;
  std::vector<CompoundToken> compound_tokens;
  std::vector<Word> words;
};

// Text(text).tag_layer('words'): tokens, compound tokens and words (spans,
// text, normalized forms; no morphology). Raises PyError where EstNLTK
// raises. Must run inside Morph::Session() (hyphenation checks use Vabamorf).
Text Segment(const U32 &text, MorphSession &morph);

// Text(text).tag_layer('morph_analysis'), the whole input as one sentence.
// Raises PyError where EstNLTK raises. Must run inside Morph::Session().
Text Analyze(const U32 &text, MorphSession &morph);

// Text(text).tag_layer('sentences') with EstNLTK's default SentenceTokenizer:
// each sentence's span from its first word's start to its last word's end,
// in code points. Raises PyError where EstNLTK raises. Must run inside
// Morph::Session(). Implemented in sentences.cpp.
std::vector<Span> Sentences(const U32 &text, MorphSession &morph);

// Exposed for tests.
std::vector<Span> Tokens(const U32 &text);

}  // namespace est
}  // namespace nk
