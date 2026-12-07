// Thin C++ facade over Vabamorf (CLinguistic + CDisambiguator) that mirrors
// the behaviour of EstNLTK's Vabamorf.analyze()/synthesize(), so the ported
// tts_preprocess_et logic sees the same analyses it was written against.
#pragma once

#include <functional>
#include <memory>
#include <string>
#include <vector>

namespace nk {

struct Analysis {
  std::string root;  // phonetic markers stripped, compound markers kept
  std::string lemma;
  std::string ending;
  std::string clitic;
  std::string partofspeech;
  std::string form;
};

struct WordAnalysis {
  std::string text;
  std::vector<Analysis> analysis;
};

// Input to the disambiguator, in EstNLTK's Vabamorf.disambiguate() shape.
struct RawAnalysis {
  std::string root;  // compound markers kept, no phonetic markers
  std::string ending;
  std::string clitic;
  std::string partofspeech;
  std::string form;
};

struct RawWord {
  std::string text;
  std::vector<RawAnalysis> analysis;
};

class MorphSession;

class Morph {
 public:
  // Throws std::runtime_error when a lexicon cannot be opened.
  Morph(const std::string &lexicon_path, const std::string &disambiguator_path);
  ~Morph();
  Morph(const Morph &) = delete;
  Morph &operator=(const Morph &) = delete;

  // Defaults match EstNLTK's VabamorfTagger.
  std::vector<WordAnalysis> analyze(const std::vector<std::string> &words,
                                    bool disambiguate = true, bool guess = true,
                                    bool propername = true);

  std::vector<std::string> synthesize(const std::string &lemma,
                                      const std::string &form,
                                      const std::string &partofspeech = "",
                                      const std::string &hint = "",
                                      bool guess = true);

  // Runs fn on the Vabamorf worker thread with direct (unqueued) access, so
  // a whole sentence's many analyse/synthesise calls cost one thread hop.
  // fn must not call back into this Morph's other methods.
  void Session(const std::function<void(MorphSession &)> &fn);

 private:
  friend class MorphSession;
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

// Vabamorf access from inside Morph::Session(); not thread-safe by design.
class MorphSession {
 public:
  // Same as Morph::analyze().
  std::vector<WordAnalysis> Analyze(const std::vector<std::string> &words,
                                    bool disambiguate, bool guess,
                                    bool propername);
  // EstNLTK Vabamorf.disambiguate(words, compound=True, phonetic=False).
  std::vector<WordAnalysis> Disambiguate(const std::vector<RawWord> &words);
  // Same as Morph::synthesize().
  std::vector<std::string> Synthesize(const std::string &lemma,
                                      const std::string &form,
                                      const std::string &partofspeech = "",
                                      const std::string &hint = "",
                                      bool guess = true);

 private:
  friend class Morph;
  explicit MorphSession(Morph::Impl *impl) : impl_(impl) {}
  Morph::Impl *impl_;
};

}  // namespace nk
