#include "data.h"

#include <stdexcept>

namespace nk {
namespace data {
namespace {
#include "gen/data.inc"
}  // namespace

std::string_view Names() { return {kNames, sizeof(kNames) - 1}; }
std::string_view Reorderings() { return {kReorderings, sizeof(kReorderings) - 1}; }
std::string_view PostagFreq() { return {kPostagFreq, sizeof(kPostagFreq) - 1}; }
std::string_view NumberRules() { return {kNumberRules, sizeof(kNumberRules) - 1}; }

std::vector<std::vector<U32>> Rows(std::string_view tsv, size_t columns) {
  std::vector<std::vector<U32>> rows;
  size_t pos = 0;
  while (pos < tsv.size()) {
    size_t eol = tsv.find('\n', pos);
    if (eol == std::string_view::npos) eol = tsv.size();
    std::string_view line = tsv.substr(pos, eol - pos);
    pos = eol + 1;
    if (!line.empty() && line.back() == '\r') line.remove_suffix(1);
    if (line.empty()) continue;
    std::vector<U32> row;
    size_t start = 0;
    for (;;) {
      size_t tab = line.find('\t', start);
      if (tab == std::string_view::npos) {
        row.push_back(FromUtf8(line.substr(start)));
        break;
      }
      row.push_back(FromUtf8(line.substr(start, tab - start)));
      start = tab + 1;
    }
    if (row.size() != columns)
      throw std::runtime_error("bad embedded data row: " + std::string(line));
    rows.push_back(std::move(row));
  }
  return rows;
}

}  // namespace data
}  // namespace nk
