// Port of TartuNLP tts_preprocess_et 1.1.0 (MIT): convert_sentence().
#pragma once

#include "morph.h"
#include "ustr.h"

namespace nk {
namespace tts {

// tts_preprocess_et.convert_sentence(sentence, accessibility). Raises PyError
// where the Python raises. Must run inside Morph::Session().
U32 ConvertSentence(const U32 &sentence, bool accessibility, MorphSession &morph);

// What the FastSpeech2 model was trained on: the text steps of TensorFlowTTS
// est/prepare_wavs_grids_multi_speaker.py around convert_sentence(), then
// EstProcessor's basic_cleaners (lower-case, collapse whitespace) and its
// symbol filter (characters outside the 43-symbol table are dropped).
U32 PrepareForModel(const U32 &sentence, bool accessibility, MorphSession &morph);

// pre_process() alone (exposed for layer-by-layer parity tests).
U32 PreProcess(const U32 &sentence, bool accessibility);

}  // namespace tts
}  // namespace nk
