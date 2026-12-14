#include "morph.h"

#include <condition_variable>
#include <deque>
#include <exception>
#include <functional>
#include <future>
#include <mutex>
#include <stdexcept>
#include <thread>

#include "proof.h"  // Vabamorf: CLinguistic, CDisambiguator, CMorphInfo(s)
#include "fscinit.h"

namespace nk {
namespace {

const std::wstring kPhoneticMarkers = L"~?]<";
const std::wstring kCompoundMarkers = L"_+=";

CFSWString ToW(const std::string &s) {
  return FSStrAtoW(CFSAString(s.c_str()), FSCP_UTF8);
}

std::string ToUtf8(const CFSWString &s) {
  CFSAString a = FSStrWtoA(s, FSCP_UTF8);
  return std::string(static_cast<const char *>(a), a.GetLength());
}

std::wstring ToStd(const CFSWString &s) {
  return std::wstring(static_cast<const wchar_t *>(s), s.GetLength());
}

std::string ToUtf8(const std::wstring &s) {
  return ToUtf8(CFSWString(s.c_str()));
}

bool IsOnly(const std::wstring &s, const std::wstring &chars) {
  if (s.empty()) return false;
  for (wchar_t c : s)
    if (chars.find(c) == std::wstring::npos) return false;
  return true;
}

std::wstring RemoveChars(std::wstring s, const std::wstring &chars) {
  std::wstring out;
  out.reserve(s.size());
  for (wchar_t c : s)
    if (chars.find(c) == std::wstring::npos) out.push_back(c);
  return out;
}

// EstNLTK morf.trim_phonetics / trim_compounds.
std::wstring TrimPhonetics(const std::wstring &root) {
  if (IsOnly(root, kPhoneticMarkers)) return root;  // '?' or '??' stays
  return RemoveChars(root, kPhoneticMarkers);
}

std::wstring TrimCompounds(const std::wstring &root) {
  if (root.size() == 1 && kCompoundMarkers.find(root[0]) != std::wstring::npos)
    return root;
  return RemoveChars(root, kCompoundMarkers);
}

std::vector<std::wstring> Split(const std::wstring &s, wchar_t sep) {
  std::vector<std::wstring> parts;
  size_t start = 0;
  for (;;) {
    size_t pos = s.find(sep, start);
    parts.push_back(s.substr(start, pos - start));
    if (pos == std::wstring::npos) return parts;
    start = pos + 1;
  }
}

// EstNLTK morf.get_group_tokens + get_lemma.
std::wstring Lemma(const std::wstring &root, const std::wstring &pos) {
  std::wstring lemma;
  const bool special =
      (root.size() == 1 && (kPhoneticMarkers + kCompoundMarkers + L"-")
                                   .find(root[0]) != std::wstring::npos);
  if (special) {
    lemma = root;
  } else {
    bool first_group = true;
    for (const std::wstring &group : Split(root, L'-')) {
      if (!first_group) lemma.push_back(L'-');
      first_group = false;
      for (const std::wstring &tok : Split(group, L'_'))
        lemma += TrimPhonetics(TrimCompounds(tok));
    }
  }
  if (pos == L"V" && lemma != L"ei" && lemma != L"ära") lemma += L"ma";
  return lemma;
}

std::string Describe(const CFSException &) {
  return "Vabamorf internal error";
}

}  // namespace

// All Vabamorf work runs on one thread: the library keeps a string memory
// pool per thread (FSCThreadInit) and is not re-entrant.
struct Morph::Impl {
  // Created and destroyed on the worker: their constructors already allocate
  // Vabamorf strings, which need the worker's string pool.
  std::unique_ptr<CLinguistic> linguistic;
  std::unique_ptr<CDisambiguator> disambiguator;

  std::mutex mu;
  std::condition_variable cv;
  std::deque<std::function<void()>> queue;
  bool stop = false;
  std::thread worker;

  Impl() {
    static std::once_flag once;
    std::call_once(once, [] { FSCInit(); });
    worker = std::thread([this] {
      FSCThreadInit();
      for (;;) {
        std::function<void()> task;
        {
          std::unique_lock<std::mutex> lock(mu);
          cv.wait(lock, [this] { return stop || !queue.empty(); });
          if (queue.empty()) break;  // stop requested and drained
          task = std::move(queue.front());
          queue.pop_front();
        }
        task();
      }
      FSCThreadTerminate();
    });
  }

  ~Impl() {
    // Close the lexicons on the worker so their strings go back to its pool.
    try {
      Run([this] {
        linguistic.reset();
        disambiguator.reset();
        return 0;
      });
    } catch (...) {
    }
    {
      std::lock_guard<std::mutex> lock(mu);
      stop = true;
    }
    cv.notify_one();
    worker.join();
  }

  template <class F>
  auto Run(F &&fn) -> decltype(fn()) {
    using R = decltype(fn());
    auto task = std::make_shared<std::packaged_task<R()>>([&fn]() -> R {
      try {
        return fn();
      } catch (const CFSException &e) {
        throw std::runtime_error(Describe(e));
      } catch (const VEAD &) {
        throw std::runtime_error("Vabamorf error");
      }
    });
    std::future<R> result = task->get_future();
    {
      std::lock_guard<std::mutex> lock(mu);
      queue.emplace_back([task] { (*task)(); });
    }
    cv.notify_one();
    return result.get();  // rethrows the task's exception, if any
  }

  // EstNLTK vabamorf.cpp applyMorfSettings(): note that once guessing is on,
  // strict abbreviation analysis stays off for the life of the object.
  void ApplySettings(bool guess, bool phonetic, bool propername) {
    linguistic->m_bStem = false;
    linguistic->m_bProperName = propername;
    linguistic->m_bGuess = guess || propername;
    if (linguistic->m_bGuess) linguistic->m_bAbbrevations = false;
    linguistic->m_bPhonetic = phonetic;
  }
};

Morph::Morph(const std::string &lexicon_path,
             const std::string &disambiguator_path)
    : impl_(new Impl) {
  try {
    impl_->Run([&] {
      impl_->linguistic.reset(new CLinguistic);
      impl_->disambiguator.reset(new CDisambiguator);
      impl_->linguistic->Open(CFSFileName(lexicon_path.c_str()));
      impl_->disambiguator->Open(CFSFileName(disambiguator_path.c_str()));
      // CLinguistic starts with strict abbreviation analysis on and EstNLTK
      // switches it off for good on its first guessing call (see
      // ApplySettings). Start in that steady state, so a non-guessing call
      // behaves the same whether or not it is the process's first call.
      impl_->linguistic->m_bAbbrevations = false;
      return 0;
    });
  } catch (const std::exception &e) {
    throw std::runtime_error(std::string("cannot open Vabamorf lexicons: ") +
                             e.what());
  }
}

Morph::~Morph() = default;

namespace {

Analysis ToAnalysis(const CMorphInfo &mi) {
  const std::wstring raw_root = ToStd(mi.m_szRoot);
  const std::wstring pos(1, mi.m_cPOS);
  Analysis a;
  a.root = ToUtf8(TrimPhonetics(raw_root));
  a.lemma = ToUtf8(Lemma(raw_root, pos));
  a.ending = ToUtf8(mi.m_szEnding);
  a.clitic = ToUtf8(mi.m_szClitic);
  a.partofspeech = ToUtf8(pos);
  a.form = ToUtf8(mi.m_szForm);
  return a;
}

}  // namespace

std::vector<WordAnalysis> MorphSession::Analyze(
    const std::vector<std::string> &words, bool disambiguate, bool guess,
    bool propername) {
  // Like EstNLTK: always ask for phonetic + compound markup, then strip the
  // phonetic markers ourselves (it does not change the analyses).
  impl_->ApplySettings(guess, /*phonetic=*/true, propername);
  CFSArray<CPTWord> pt_words;
  for (const std::string &w : words) pt_words.AddItem(CPTWord(ToW(w)));
  CFSArray<CMorphInfos> results = impl_->linguistic->AnalyzeSentence(pt_words);
  if (disambiguate) results = impl_->disambiguator->Disambiguate(results);

  std::vector<WordAnalysis> out;
  out.reserve(words.size());
  for (INTPTR i = 0; i < results.GetSize(); ++i) {
    WordAnalysis wa;
    wa.text = i < static_cast<INTPTR>(words.size()) ? words[i]
                                                    : ToUtf8(results[i].m_szWord);
    const CFSArray<CMorphInfo> &infos = results[i].m_MorphInfo;
    for (INTPTR j = 0; j < infos.GetSize(); ++j)
      wa.analysis.push_back(ToAnalysis(infos[j]));
    out.push_back(std::move(wa));
  }
  return out;
}

// EstNLTK vabamorf.cpp Vabamorf::disambiguate() + morf.py postprocess_result().
std::vector<WordAnalysis> MorphSession::Disambiguate(
    const std::vector<RawWord> &words) {
  CFSArray<CMorphInfos> infos;
  for (const RawWord &w : words) {
    CMorphInfos mi;
    mi.m_szWord = ToW(w.text);
    for (const RawAnalysis &a : w.analysis) {
      CMorphInfo info;
      info.m_szRoot = ToW(a.root);
      info.m_szEnding = ToW(a.ending);
      info.m_szClitic = ToW(a.clitic);
      // The wrapper takes the first byte of the UTF-8 POS string.
      if (!a.partofspeech.empty())
        info.m_cPOS = static_cast<unsigned char>(a.partofspeech[0]);
      info.m_szForm = ToW(a.form);
      mi.m_MorphInfo.AddItem(info);
    }
    infos.AddItem(mi);
  }
  infos = impl_->disambiguator->Disambiguate(infos);
  std::vector<WordAnalysis> out;
  out.reserve(infos.GetSize());
  for (INTPTR i = 0; i < infos.GetSize(); ++i) {
    WordAnalysis wa;
    wa.text = ToUtf8(infos[i].m_szWord);
    for (INTPTR j = 0; j < infos[i].m_MorphInfo.GetSize(); ++j)
      wa.analysis.push_back(ToAnalysis(infos[i].m_MorphInfo[j]));
    out.push_back(std::move(wa));
  }
  if (out.size() != words.size())
    throw std::runtime_error("Vabamorf disambiguator changed the word count");
  return out;
}

std::vector<std::string> MorphSession::Synthesize(const std::string &lemma,
                                                  const std::string &form,
                                                  const std::string &partofspeech,
                                                  const std::string &hint,
                                                  bool guess) {
  impl_->ApplySettings(guess, /*phonetic=*/false, /*propername=*/false);
  CMorphInfo input;
  input.m_szRoot = ToW(lemma);
  input.m_cPOS = partofspeech.empty() ? L'*' : ToW(partofspeech)[0];
  input.m_szForm = ToW(form);
  CFSArray<CMorphInfo> results = impl_->linguistic->Synthesize(input, ToW(hint));
  std::vector<std::string> out;
  for (INTPTR i = 0; i < results.GetSize(); ++i)
    out.push_back(ToUtf8(results[i].m_szRoot + results[i].m_szEnding +
                         results[i].m_szClitic));
  return out;
}

void Morph::Session(const std::function<void(MorphSession &)> &fn) {
  impl_->Run([&] {
    MorphSession session(impl_.get());
    fn(session);
    return 0;
  });
}

std::vector<WordAnalysis> Morph::analyze(const std::vector<std::string> &words,
                                         bool disambiguate, bool guess,
                                         bool propername) {
  std::vector<WordAnalysis> out;
  Session([&](MorphSession &s) {
    out = s.Analyze(words, disambiguate, guess, propername);
  });
  return out;
}

std::vector<std::string> Morph::synthesize(const std::string &lemma,
                                           const std::string &form,
                                           const std::string &partofspeech,
                                           const std::string &hint,
                                           bool guess) {
  std::vector<std::string> out;
  Session([&](MorphSession &s) {
    out = s.Synthesize(lemma, form, partofspeech, hint, guess);
  });
  return out;
}

}  // namespace nk
