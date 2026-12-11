// JNI bindings for ee.ut.cs.nlp.neurokone.NkNorm (Android only).
//
// Text crosses the boundary as UTF-8 byte arrays, not jstring: JNI's
// GetStringUTFChars/NewStringUTF use "modified UTF-8", which encodes
// characters outside the BMP (emoji, some symbols) as surrogate pairs that
// nknorm's UTF-8 decoder would reject.
//
// Privacy: nothing here logs the text; error messages never contain it.

#include <jni.h>

#include <cstdint>
#include <string>

#include "nknorm.h"

namespace {

void ThrowNormalize(JNIEnv *env, const char *msg) {
  jclass cls = env->FindClass("java/lang/IllegalStateException");
  if (cls) env->ThrowNew(cls, msg);
}

nk_normalizer *Handle(jlong h) {
  return reinterpret_cast<nk_normalizer *>(static_cast<intptr_t>(h));
}

}  // namespace

extern "C" {

JNIEXPORT jlong JNICALL Java_ee_ut_cs_nlp_neurokone_NkNorm_nativeOpen(
    JNIEnv *env, jclass, jstring lexicon, jstring disambiguator) {
  // File paths under the app's own data directory: plain ASCII, so modified
  // UTF-8 is fine here.
  const char *lex = env->GetStringUTFChars(lexicon, nullptr);
  const char *dis = env->GetStringUTFChars(disambiguator, nullptr);
  char err[256] = {0};
  nk_normalizer *nk = (lex && dis) ? nk_open(lex, dis, err, sizeof err) : nullptr;
  if (lex) env->ReleaseStringUTFChars(lexicon, lex);
  if (dis) env->ReleaseStringUTFChars(disambiguator, dis);
  if (!nk) {
    ThrowNormalize(env, err[0] ? err : "nk_open failed");
    return 0;
  }
  return static_cast<jlong>(reinterpret_cast<intptr_t>(nk));
}

JNIEXPORT jbyteArray JNICALL Java_ee_ut_cs_nlp_neurokone_NkNorm_nativeNormalize(
    JNIEnv *env, jclass, jlong handle, jbyteArray utf8, jint flags) {
  if (!handle || !utf8) {
    ThrowNormalize(env, "normalizer not open");
    return nullptr;
  }
  const jsize n = env->GetArrayLength(utf8);
  std::string in(static_cast<size_t>(n), '\0');
  if (n > 0) {
    env->GetByteArrayRegion(utf8, 0, n, reinterpret_cast<jbyte *>(&in[0]));
  }
  char err[256] = {0};
  char *out = nk_normalize(Handle(handle), in.c_str(),
                           static_cast<unsigned>(flags), err, sizeof err);
  if (!out) {
    ThrowNormalize(env, err[0] ? err : "nk_normalize failed");
    return nullptr;
  }
  const size_t len = std::char_traits<char>::length(out);
  jbyteArray result = env->NewByteArray(static_cast<jsize>(len));
  if (result && len > 0) {
    env->SetByteArrayRegion(result, 0, static_cast<jsize>(len),
                            reinterpret_cast<const jbyte *>(out));
  }
  nk_free(out);
  return result;
}

// nk_split(): the sentences as one UTF-8 byte array, each followed by a 0
// byte (NkNorm.java splits it), so no modified-UTF-8 strings are needed.
JNIEXPORT jbyteArray JNICALL Java_ee_ut_cs_nlp_neurokone_NkNorm_nativeSplit(
    JNIEnv *env, jclass, jlong handle, jbyteArray utf8, jint flags) {
  if (!handle || !utf8) {
    ThrowNormalize(env, "normalizer not open");
    return nullptr;
  }
  const jsize n = env->GetArrayLength(utf8);
  std::string in(static_cast<size_t>(n), '\0');
  if (n > 0) {
    env->GetByteArrayRegion(utf8, 0, n, reinterpret_cast<jbyte *>(&in[0]));
  }
  char err[256] = {0};
  size_t count = 0;
  char *out = nk_split(Handle(handle), in.c_str(), static_cast<unsigned>(flags),
                       &count, err, sizeof err);
  if (!out) {
    ThrowNormalize(env, err[0] ? err : "nk_split failed");
    return nullptr;
  }
  size_t len = 0;
  for (size_t i = 0; i < count; ++i) len += std::char_traits<char>::length(out + len) + 1;
  jbyteArray result = env->NewByteArray(static_cast<jsize>(len));
  if (result && len > 0) {
    env->SetByteArrayRegion(result, 0, static_cast<jsize>(len),
                            reinterpret_cast<const jbyte *>(out));
  }
  nk_free(out);
  return result;
}

JNIEXPORT jstring JNICALL Java_ee_ut_cs_nlp_neurokone_NkNorm_nativeVersion(
    JNIEnv *env, jclass) {
  return env->NewStringUTF(nk_version());
}

}  // extern "C"
