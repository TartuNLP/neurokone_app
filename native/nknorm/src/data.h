// Data tables embedded from the reference packages (see gen/data.inc).
#pragma once

#include <string_view>
#include <vector>

#include "ustr.h"

namespace nk {
namespace data {

std::string_view Names();        // tts_preprocess_et data/names.txt
std::string_view Reorderings();  // EstNLTK reorderings (TSV with header)
std::string_view PostagFreq();   // EstNLTK postag frequencies (TSV with header)
std::string_view NumberRules();  // number_re, suffix, pos, form, ending (TSV)

// Splits TSV text into rows of exactly `columns` fields; empty lines skipped.
std::vector<std::vector<U32>> Rows(std::string_view tsv, size_t columns);

}  // namespace data
}  // namespace nk
