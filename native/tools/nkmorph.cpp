// Host-side driver for the nknorm C API, used by the parity tests
// (native/tests/) to compare against the Python EstNLTK reference.
//
//   nkmorph ET_DCT ET3_DCT analyze   < sentences   one JSON array per line;
//                                                  input tokens space-separated
//   nkmorph ET_DCT ET3_DCT synth     < tsv         lemma<TAB>form[<TAB>pos[<TAB>hint]]
//   nkmorph ET_DCT ET3_DCT mem                     load time + memory footprint
//   nkmorph ET_DCT ET3_DCT normalize [--acc] [--model] < sentences   one output per line
//                                                  ("!ERROR <message>" on failure)
//   nkmorph ET_DCT ET3_DCT layers [--acc] [--model] < sentences   nk_layers_json per line
//   nkmorph ET_DCT ET3_DCT sentences < texts       nk_sentences_json per text, one line each
//   nkmorph ET_DCT ET3_DCT split [--braces] < texts   nk_split per text as a JSON array of
//                                                  strings ("!ERROR <message>" on failure)
//                                                  texts are NUL-separated (they may hold
//                                                  newlines); stderr gets the timing
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <iostream>
#include <sstream>
#include <string>
#include <vector>

#if defined(__APPLE__)
#include <mach/mach.h>
#endif
#include <sys/resource.h>

#include "nknorm.h"

namespace {

double FootprintMB() {
#if defined(__APPLE__)
  // phys_footprint is what iOS's jetsam limit is enforced against.
  task_vm_info_data_t info;
  mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
  if (task_info(mach_task_self(), TASK_VM_INFO,
                reinterpret_cast<task_info_t>(&info), &count) == KERN_SUCCESS)
    return info.phys_footprint / 1048576.0;
#endif
  struct rusage ru;
  getrusage(RUSAGE_SELF, &ru);
  return ru.ru_maxrss / 1024.0;  // Linux: KB
}

std::vector<std::string> SplitOn(const std::string &s, char sep) {
  std::vector<std::string> out;
  std::stringstream ss(s);
  std::string item;
  while (std::getline(ss, item, sep)) out.push_back(item);
  return out;
}

}  // namespace

int main(int argc, char **argv) {
  unsigned acc = 0;  // nk_normalize flags
  unsigned braces = 0;  // nk_split flags
  for (int i = 4; i < argc; ++i) {
    if (std::strcmp(argv[i], "--braces") == 0) {
      braces = NK_KEEP_BRACES;
    } else if (std::strcmp(argv[i], "--acc") == 0) {
      acc |= NK_ACCESSIBILITY;
    } else if (std::strcmp(argv[i], "--model") == 0) {
      acc |= NK_MODEL_TEXT;
    } else {
      argc = 0;  // usage error
    }
  }
  if (argc < 4) {
    std::fprintf(stderr,
                 "usage: %s ET_DCT ET3_DCT analyze|synth|mem|normalize|layers|sentences|split [--acc] [--model] [--braces]\n",
                 argv[0]);
    return 2;
  }
  const std::string mode = argv[3];
  const double before = FootprintMB();
  const auto t0 = std::chrono::steady_clock::now();
  char err[256] = {0};
  nk_normalizer *nk = nk_open(argv[1], argv[2], err, sizeof err);
  const auto t1 = std::chrono::steady_clock::now();
  if (!nk) {
    std::fprintf(stderr, "nk_open failed: %s\n", err);
    return 1;
  }

  if (mode == "mem") {
    char *warm = nk_analyze_json(nk, "Kohtusin\neile\n5\nsõbraga\n.", 1);
    nk_free(warm);
    const double after_load = FootprintMB();
    std::printf("load %.0f ms, footprint before %.1f MB, after %.1f MB (+%.1f MB)\n",
                std::chrono::duration<double, std::milli>(t1 - t0).count(),
                before, after_load, after_load - before);
    // First nk_normalize() compiles the regexes and parses the data tables.
    const auto t2 = std::chrono::steady_clock::now();
    char *first = nk_normalize(nk, "Kohtusin 3. mail kell 14.30 viie sõbraga.", 0, nullptr, 0);
    const auto t3 = std::chrono::steady_clock::now();
    nk_free(first);
    const double after_first = FootprintMB();
    std::string line;
    double peak = after_first;
    int n = 0;
    const auto t4 = std::chrono::steady_clock::now();
    while (std::getline(std::cin, line)) {
      char *out = nk_normalize(nk, line.c_str(), 0, nullptr, 0);
      nk_free(out);
      ++n;
      if (n % 200 == 0) peak = std::max(peak, FootprintMB());
    }
    const auto t5 = std::chrono::steady_clock::now();
    peak = std::max(peak, FootprintMB());
    std::printf("first nk_normalize %.0f ms, footprint %.1f MB (+%.1f MB over load)\n",
                std::chrono::duration<double, std::milli>(t3 - t2).count(),
                after_first, after_first - after_load);
    if (n)
      std::printf("%d sentences from stdin: %.2f ms/sentence, peak footprint %.1f MB\n", n,
                  std::chrono::duration<double, std::milli>(t5 - t4).count() / n, peak);
  } else if (mode == "analyze") {
    std::string line;
    while (std::getline(std::cin, line)) {
      std::string tokens;
      for (const std::string &t : SplitOn(line, ' '))
        if (!t.empty()) tokens += t + "\n";
      char *json = nk_analyze_json(nk, tokens.c_str(), 1);
      std::printf("%s\n", json ? json : "null");
      nk_free(json);
    }
  } else if (mode == "synth") {
    std::string line;
    while (std::getline(std::cin, line)) {
      std::vector<std::string> f = SplitOn(line, '\t');
      while (f.size() < 4) f.push_back("");
      char *json = nk_synthesize_json(nk, f[0].c_str(), f[1].c_str(),
                                      f[2].c_str(), f[3].c_str());
      std::printf("%s\n", json ? json : "null");
      nk_free(json);
    }
  } else if (mode == "normalize") {
    std::string line;
    while (std::getline(std::cin, line)) {
      char nerr[512] = {0};
      char *out = nk_normalize(nk, line.c_str(), acc, nerr, sizeof nerr);
      if (out)
        std::printf("%s\n", out);
      else
        std::printf("!ERROR %s\n", nerr);
      std::fflush(stdout);
      nk_free(out);
    }
  } else if (mode == "sentences" || mode == "split") {
    std::string text;
    double ms = 0;
    size_t n = 0, chars = 0;
    while (std::getline(std::cin, text, '\0')) {
      const auto a = std::chrono::steady_clock::now();
      if (mode == "sentences") {
        char *json = nk_sentences_json(nk, text.c_str());
        ms += std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - a).count();
        std::printf("%s\n", json ? json : "null");
        nk_free(json);
      } else {
        char serr[512] = {0};
        size_t count = 0;
        char *out = nk_split(nk, text.c_str(), braces, &count, serr, sizeof serr);
        ms += std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - a).count();
        if (!out) {
          std::printf("!ERROR %s\n", serr);
        } else {
          std::string json = "[";
          size_t seen = 0;
          for (const char *p = out; *p; p += std::strlen(p) + 1, ++seen) {
            if (seen) json += ", ";
            json += '"';
            for (const unsigned char *q = reinterpret_cast<const unsigned char *>(p); *q; ++q) {
              if (*q == '"' || *q == '\\') {
                json += '\\';
                json += static_cast<char>(*q);
              } else if (*q < 0x20) {
                char esc[8];
                std::snprintf(esc, sizeof esc, "\\u%04x", *q);
                json += esc;
              } else {
                json += static_cast<char>(*q);
              }
            }
            json += '"';
          }
          json += "]";
          if (seen != count) json = "!ERROR count mismatch";
          std::printf("%s\n", json.c_str());
        }
        nk_free(out);
      }
      std::fflush(stdout);
      ++n;
      chars += text.size();
    }
    if (n)
      std::fprintf(stderr, "%zu texts, %zu bytes: %.3f ms/text, %.2f us/byte\n", n, chars,
                   ms / n, 1000 * ms / static_cast<double>(chars ? chars : 1));
  } else if (mode == "layers") {
    std::string line;
    while (std::getline(std::cin, line)) {
      char *json = nk_layers_json(nk, line.c_str(), acc);
      std::printf("%s\n", json ? json : "null");
      std::fflush(stdout);
      nk_free(json);
    }
  } else {
    std::fprintf(stderr, "unknown mode %s\n", mode.c_str());
    nk_close(nk);
    return 2;
  }
  nk_close(nk);
  return 0;
}
