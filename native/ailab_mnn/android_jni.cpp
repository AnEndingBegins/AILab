#include <jni.h>
#include <string>
#include <vector>
#include "mnn/mnn_pocket_engine.h"
#include "sentencepiece_processor.h"
namespace {
ailab::MnnPocketEngine engine;
std::string utf8(JNIEnv* env, jbyteArray value) {
  if (!value) return {};
  std::string text(env->GetArrayLength(value), '\0');
  env->GetByteArrayRegion(value, 0, text.size(), reinterpret_cast<jbyte*>(text.data()));
  return text;
}
void fail(JNIEnv* env, const std::string& message) {
  env->ThrowNew(env->FindClass("java/lang/IllegalStateException"), message.c_str());
}
}
#define JNI_FN(name) Java_com_example_onnx_1mobile_1demo_digitalhuman_NativeModels_##name
extern "C" JNIEXPORT void JNICALL JNI_FN(prepare)(JNIEnv*, jobject) { engine.prepare(); }
extern "C" JNIEXPORT void JNICALL JNI_FN(interrupt)(JNIEnv*, jobject) { engine.interrupt(); }
extern "C" JNIEXPORT void JNICALL JNI_FN(release)(JNIEnv*, jobject) { engine.dispose(); }
extern "C" JNIEXPORT void JNICALL JNI_FN(load)(JNIEnv* env, jobject, jbyteArray path) {
  try {
    std::string error;
    if (!engine.initialize(utf8(env, path), &error)) fail(env, error);
  } catch (const std::exception& e) { fail(env, e.what()); }
}
extern "C" JNIEXPORT void JNICALL JNI_FN(generate)(JNIEnv* env, jobject, jbyteArray prompt, jobjectArray history, jobject callback) {
  try {
    std::vector<std::pair<std::string, std::string>> messages;
    for (jsize i = 0; i < env->GetArrayLength(history); ++i) {
      auto bytes = static_cast<jbyteArray>(env->GetObjectArrayElement(history, i));
      messages.emplace_back(i % 2 == 0 ? "user" : "assistant", utf8(env, bytes));
      env->DeleteLocalRef(bytes);
    }
    engine.setHistory(std::move(messages));
    auto type = env->GetObjectClass(callback);
    auto method = env->GetMethodID(type, "onText", "([B)V");
    std::string error;
    engine.generate(utf8(env, prompt), [&](const std::string& text) {
      auto bytes = env->NewByteArray(text.size());
      env->SetByteArrayRegion(bytes, 0, text.size(), reinterpret_cast<const jbyte*>(text.data()));
      env->CallVoidMethod(callback, method, bytes);
      env->DeleteLocalRef(bytes);
      if (env->ExceptionCheck()) engine.interrupt();
    }, &error);
    env->DeleteLocalRef(type);
    if (!error.empty() && !env->ExceptionCheck()) fail(env, error);
  } catch (const std::exception& e) { fail(env, e.what()); }
}
extern "C" JNIEXPORT jintArray JNICALL JNI_FN(tokenize)(JNIEnv* env, jobject, jbyteArray path, jbyteArray text) {
  try {
    sentencepiece::SentencePieceProcessor sp;
    auto status = sp.Load(utf8(env, path));
    if (!status.ok()) { fail(env, status.ToString()); return nullptr; }
    std::vector<int> ids;
    status = sp.Encode(utf8(env, text), &ids);
    if (!status.ok()) { fail(env, status.ToString()); return nullptr; }
    auto result = env->NewIntArray(ids.size());
    env->SetIntArrayRegion(result, 0, ids.size(), ids.data());
    return result;
  } catch (const std::exception& e) { fail(env, e.what()); return nullptr; }
}
