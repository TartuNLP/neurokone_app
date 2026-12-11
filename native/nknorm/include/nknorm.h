/*
 * nknorm — Estonian text normalisation for the Neurokone TTS engines.
 *
 * C API shared by the Android engine (JNI: nknorm/src/android_jni.cpp), the
 * Apple speech extensions and the iOS app (Swift, module NkNormC). The
 * Flutter app reaches it through a method channel to those. All strings are
 * UTF-8.
 *
 * Threading: every function may be called from any thread. Calls on one
 * handle are serialised internally onto a single worker thread, because
 * Vabamorf keeps per-thread string pools.
 *
 * Privacy: nothing in this library logs or stores the text it is given.
 */
#ifndef NKNORM_H
#define NKNORM_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define NK_API __attribute__((visibility("default")))

typedef struct nk_normalizer nk_normalizer;

/* Library version, e.g. "0.2.0". */
NK_API const char *nk_version(void);

/*
 * Loads the Vabamorf lexicons (et.dct, et3.dct). Takes ~150 ms and ~20 MB on
 * an M-series Mac. Returns NULL on failure and, if err is non-NULL, writes a
 * NUL-terminated message of at most err_len bytes.
 */
NK_API nk_normalizer *nk_open(const char *lexicon_path,
                              const char *disambiguator_path,
                              char *err, size_t err_len);

NK_API void nk_close(nk_normalizer *nk);

/*
 * Diagnostics: morphological analysis of one sentence whose tokens are
 * separated by '\n'. Returns JSON in EstNLTK's Vabamorf.analyze() shape:
 *   [{"text": ..., "analysis": [{"root", "lemma", "ending", "clitic",
 *                                "partofspeech", "form"}, ...]}, ...]
 * Free the result with nk_free(). Returns NULL on error.
 */
NK_API char *nk_analyze_json(nk_normalizer *nk, const char *tokens,
                             int disambiguate);

/*
 * Diagnostics: generates word forms of a lemma, e.g. ("viis", "pl kom") ->
 * ["viitega"]. pos and hint may be NULL. Returns a JSON array of strings;
 * free with nk_free(). Returns NULL on error.
 */
NK_API char *nk_synthesize_json(nk_normalizer *nk, const char *lemma,
                                const char *form, const char *pos,
                                const char *hint);

/*
 * Splits text into sentences the way EstNLTK's SentenceTokenizer does, i.e.
 * the sentences tts_preprocess_et normalises (NLTK Punkt with its Estonian
 * model, run on EstNLTK's words, plus EstNLTK's corrections): no break after
 * abbreviations ("dr.", "prof.", "jne."), initials, ordinals or dates, but
 * one at "…", "?!" and a paragraph break ("\n\n"). Pass each sentence to
 * nk_normalize().
 *
 * The sentences partition the text: each runs from its first word up to the
 * next sentence's first word, without surrounding whitespace, so no
 * character is dropped. They come back in one buffer, each NUL-terminated
 * UTF-8, followed by an empty string (an extra NUL); free it with nk_free().
 * count, if non-NULL, receives the number of sentences (0 for text without
 * words). Returns NULL on failure (inputs on which EstNLTK raises); err as in
 * nk_normalize().
 *
 * flags: 0, or NK_KEEP_BRACES to never end a sentence inside "{...}" (the
 * apps' markup for text passed to the model verbatim), pairing braces like
 * the regex \{(.+?)\} from left to right.
 */
#define NK_KEEP_BRACES 4u
NK_API char *nk_split(nk_normalizer *nk, const char *text, unsigned flags,
                      size_t *count, char *err, size_t err_len);

/*
 * Diagnostics for the parity tests: the sentence spans of text as JSON
 * [[start, end], ...] in code points, exactly as EstNLTK's sentences layer
 * (first word's start, last word's end). Free with nk_free(); NULL on error.
 */
NK_API char *nk_sentences_json(nk_normalizer *nk, const char *text);

/* nk_normalize() / nk_layers_json() flags */
#define NK_ACCESSIBILITY 1u /* spell out ?!, mark capitals (tts_preprocess_et option) */
#define NK_MODEL_TEXT 2u    /* also apply the training-data text steps (see below) */

/*
 * Normalises one sentence for the TTS models: numbers, ordinals, dates,
 * units, symbols and abbreviations become words that agree with their
 * context ("5 sõbraga" -> "viie sõbraga"), exactly like TartuNLP's
 * tts_preprocess_et.convert_sentence(sentence, accessibility), which the
 * FastSpeech2 training transcripts went through, with one fix: every group
 * of a space-grouped number is joined ("1 374 687" is one number; upstream
 * reads it as two). Pass one sentence at a time.
 *
 * With NK_MODEL_TEXT the result is what the model was trained on: the text
 * steps of TensorFlowTTS est/prepare_wavs_grids_multi_speaker.py around
 * convert_sentence(), lower-casing, whitespace collapsing, and only the 43
 * model symbols kept — ready for the character encoder.
 *
 * Returns a NUL-terminated UTF-8 string to free with nk_free(), or NULL on
 * failure (inputs on which the Python reference raises an exception also
 * fail here); if err is non-NULL, a message of at most err_len bytes is
 * written. The message never contains the input text.
 */
NK_API char *nk_normalize(nk_normalizer *nk, const char *sentence,
                          unsigned flags, char *err, size_t err_len);

/*
 * Diagnostics for the parity tests: the intermediate layers of
 * nk_normalize() as JSON:
 *   {"pre": pre_process() output,
 *    "compound_tokens": [{"start", "end", "type": [...], "normalized"}],
 *    "words": [{"start", "end", "text", "normalized",
 *               "analysis": [{"lemma", "root", "ending", "clitic", "form",
 *                             "partofspeech", "normalized_text"}]}],
 *    "out": final output or null, "error": message or null}
 * Offsets are in code points. Free with nk_free().
 */
NK_API char *nk_layers_json(nk_normalizer *nk, const char *sentence,
                            unsigned flags);

NK_API void nk_free(char *s);

#ifdef __cplusplus
}
#endif

#endif /* NKNORM_H */
