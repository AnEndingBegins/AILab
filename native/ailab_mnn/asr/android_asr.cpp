#include <jni.h>
#include <MNN/Interpreter.hpp>
#include <MNN/Tensor.hpp>
#include <kaldi-native-fbank/csrc/online-feature.h>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <fstream>
#include <map>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
using Host = std::unique_ptr<MNN::Tensor>;
Host host(MNN::Tensor* value) {
  if (!value) throw std::runtime_error("Missing X-ASR tensor");
  return Host(new MNN::Tensor(value, MNN::Tensor::CAFFE));
}
// Every interpreter/session is owned by the single inference worker, including destruction.
class Graph {
  std::unique_ptr<MNN::Interpreter> engine;
  MNN::Session* session = nullptr;
 public:
  std::map<std::string, Host> inputs;
  explicit Graph(const std::string& path) {
    engine.reset(MNN::Interpreter::createFromFile(path.c_str()));
    if (!engine) throw std::runtime_error("Cannot open X-ASR MNN graph");
    MNN::ScheduleConfig config;
    config.type = MNN_FORWARD_CPU;
    config.numThread = 2;
    MNN::BackendConfig backend;
    // FP16 weight storage; high precision matches the validated reference path.
    backend.precision = MNN::BackendConfig::Precision_High;
    config.backendConfig = &backend;
    session = engine->createSession(config);
    if (!session) throw std::runtime_error("Cannot create X-ASR MNN session");
  }
  void shape(const std::string& name, const std::vector<int>& dims) {
    auto tensor = engine->getSessionInput(session, name.c_str());
    if (!tensor) throw std::runtime_error("X-ASR input contract mismatch: " + name);
    engine->resizeTensor(tensor, dims);
  }
  void allocate() {
    engine->resizeSession(session);
    for (const auto& entry : engine->getSessionInputAll(session)) {
      inputs.emplace(entry.first, host(entry.second));
      std::memset(inputs.at(entry.first)->host<void>(), 0, inputs.at(entry.first)->size());
    }
  }
  std::map<std::string, Host> run() {
    for (const auto& entry : inputs) {
      if (!engine->getSessionInput(session, entry.first.c_str())->copyFromHostTensor(entry.second.get()))
        throw std::runtime_error("Cannot copy X-ASR input");
    }
    if (engine->runSession(session) != MNN::NO_ERROR) throw std::runtime_error("X-ASR inference failed");
    std::map<std::string, Host> outputs;
    for (const auto& entry : engine->getSessionOutputAll(session)) {
      auto value = host(entry.second);
      if (!entry.second->copyToHostTensor(value.get())) throw std::runtime_error("Cannot copy X-ASR output");
      outputs.emplace(entry.first, std::move(value));
    }
    return outputs;
  }
};

class Recognizer {
  Graph encoder, decoder, joiner;
  std::unique_ptr<knf::OnlineFbank> fbank;
  std::map<int, std::string> symbols;
  int context[2] = {-1, 0};
  int unk = -999, frame = 0, popped = 0, blanks = 0;
  Host decoderOutput;
  std::string transcript;
 public:
  explicit Recognizer(const std::string& root)
      : encoder(root + "/encoder-160ms.mnn"), decoder(root + "/decoder-160ms.mnn"),
        joiner(root + "/joiner-160ms.mnn") {
    encoder.shape("x", {1, 29, 80});
    const int layers[] = {2, 2, 4, 5, 4, 2}, dims[] = {192, 256, 512, 768, 512, 256};
    const int left[] = {96, 48, 24, 12, 24, 48}, heads[] = {4, 4, 4, 8, 4, 4};
    for (int stack = 0, layer = 0; stack < 6; ++stack) {
      for (int i = 0; i < layers[stack]; ++i, ++layer) {
        const auto suffix = "_" + std::to_string(layer);
        encoder.shape("cached_key" + suffix, {left[stack], 1, heads[stack] * 32});
        encoder.shape("cached_nonlin_attn" + suffix, {1, 1, left[stack], dims[stack] * 3 / 4});
        for (auto name : {"cached_val1", "cached_val2"})
          encoder.shape(name + suffix, {left[stack], 1, heads[stack] * 12});
        for (auto name : {"cached_conv1", "cached_conv2"})
          encoder.shape(name + suffix, {1, dims[stack], stack < 2 || stack == 5 ? 15 : 7});
      }
    }
    encoder.shape("embed_states", {1, 128, 3, 19});
    encoder.shape("processed_lens", {1});
    encoder.allocate();
    decoder.shape("y", {1, 2}); decoder.allocate();
    joiner.shape("encoder_out", {1, 512}); joiner.shape("decoder_out", {1, 512}); joiner.allocate();
    knf::FbankOptions options;
    options.frame_opts.dither = 0;
    options.frame_opts.snip_edges = false;
    options.mel_opts.num_bins = 80;
    options.mel_opts.high_freq = -400;
    fbank = std::make_unique<knf::OnlineFbank>(options);
    std::ifstream tokens(root + "/tokens.txt");
    std::string line;
    while (std::getline(tokens, line)) {
      const auto separator = line.find_last_of(' ');
      if (separator == std::string::npos) throw std::runtime_error("Invalid X-ASR vocabulary");
      auto token = line.substr(0, separator);
      const int id = std::stoi(line.substr(separator + 1));
      if (token == "<unk>") unk = id;
      symbols.emplace(id, token);
    }
    if (symbols.size() != 5000) throw std::runtime_error("X-ASR vocabulary does not match graph");
    updateDecoder();
  }
  void updateDecoder() {
    auto input = decoder.inputs.at("y").get();
    if (input->getType().code != halide_type_int || input->getType().bits != 32)
      throw std::runtime_error("Unsupported decoder index type");
    std::copy(context, context + 2, input->host<int>());
    auto result = decoder.run();
    decoderOutput = std::move(result.begin()->second);
  }
  std::string accept(const float* samples, int count, bool finished) {
    fbank->AcceptWaveform(16000, samples, count);
    if (finished) {
      std::vector<float> tail(4800, 0);
      fbank->AcceptWaveform(16000, tail.data(), tail.size());
      fbank->InputFinished();
    }
    while (fbank->NumFramesReady() >= frame + 29) {
      auto features = encoder.inputs.at("x")->host<float>();
      for (int i = 0; i < 29; ++i) std::copy_n(fbank->GetFrame(frame + i), 80, features + i * 80);
      auto outputs = encoder.run();
      for (auto& entry : outputs) {
        if (entry.first.rfind("new_", 0) != 0) continue;
        auto& input = encoder.inputs.at(entry.first.substr(4));
        if (input->size() != entry.second->size()) throw std::runtime_error("X-ASR cache contract mismatch");
        std::memcpy(input->host<void>(), entry.second->host<void>(), input->size());
      }
      auto values = outputs.at("encoder_out").get();
      if (values->shape() != std::vector<int>({1, 4, 512})) throw std::runtime_error("X-ASR encoder shape mismatch");
      for (int i = 0; i < 4; ++i) {
        std::copy_n(values->host<float>() + i * 512, 512, joiner.inputs.at("encoder_out")->host<float>());
        std::copy_n(decoderOutput->host<float>(), 512, joiner.inputs.at("decoder_out")->host<float>());
        auto logits = joiner.run();
        const auto tensor = logits.begin()->second.get();
        if (tensor->elementSize() != 5000) throw std::runtime_error("X-ASR logits mismatch");
        const auto start = tensor->host<float>();
        const int token = std::max_element(start, start + 5000) - start;
        if (token != 0 && token != unk) {
          context[0] = context[1]; context[1] = token;
          transcript += symbols.at(token); blanks = 0;
          updateDecoder();
        } else ++blanks;
      }
      frame += 16;
      fbank->Pop(frame - popped); popped = frame;
    }
    std::string text = transcript;
    const std::string marker = "\xE2\x96\x81";
    for (size_t pos = 0; (pos = text.find(marker, pos)) != std::string::npos;) text.replace(pos, marker.size(), " ");
    return text;
  }
  bool endpoint() const { return !transcript.empty() && blanks >= 30; }
};
void fail(JNIEnv* env, const char* message) {
  env->ThrowNew(env->FindClass("java/lang/IllegalStateException"), message);
}
}
#define ASR_FN(name) Java_com_example_onnx_1mobile_1demo_digitalhuman_NativeAsr_##name
extern "C" JNIEXPORT jlong JNICALL ASR_FN(create)(JNIEnv* env, jobject, jbyteArray path) {
  try {
    std::string root(env->GetArrayLength(path), '\0');
    env->GetByteArrayRegion(path, 0, root.size(), reinterpret_cast<jbyte*>(root.data()));
    return reinterpret_cast<jlong>(new Recognizer(root));
  } catch (const std::exception& e) { fail(env, e.what()); return 0; }
}
extern "C" JNIEXPORT jbyteArray JNICALL ASR_FN(accept)(JNIEnv* env, jobject, jlong ptr, jfloatArray pcm, jboolean finished) {
  try {
    if (!ptr) throw std::runtime_error("X-ASR has been released");
    const int count = env->GetArrayLength(pcm);
    if (count > 6400) throw std::runtime_error("Oversized X-ASR audio chunk");
    std::vector<float> samples(count);
    env->GetFloatArrayRegion(pcm, 0, count, samples.data());
    auto text = reinterpret_cast<Recognizer*>(ptr)->accept(samples.data(), count, finished);
    auto result = env->NewByteArray(text.size());
    env->SetByteArrayRegion(result, 0, text.size(), reinterpret_cast<const jbyte*>(text.data()));
    return result;
  } catch (const std::exception& e) { fail(env, e.what()); return nullptr; }
}
extern "C" JNIEXPORT jboolean JNICALL ASR_FN(endpoint)(JNIEnv*, jobject, jlong ptr) {
  return ptr && reinterpret_cast<Recognizer*>(ptr)->endpoint();
}
extern "C" JNIEXPORT void JNICALL ASR_FN(release)(JNIEnv*, jobject, jlong ptr) {
  delete reinterpret_cast<Recognizer*>(ptr);
}
#ifdef AILAB_ASR_SMOKE
#include <iostream>
int main(int argc, char** argv) {
  if (argc != 3) return 2;
  try {
    Recognizer recognizer(argv[1]);
    std::ifstream pcm(argv[2], std::ios::binary);
    if (!pcm) throw std::runtime_error("Cannot open PCM16 sample");
    std::vector<int16_t> shorts(1600);
    std::vector<float> samples(1600);
    while (pcm.read(reinterpret_cast<char*>(shorts.data()), shorts.size() * 2) || pcm.gcount()) {
      const auto count = pcm.gcount() / 2;
      for (int i = 0; i < count; ++i) samples[i] = shorts[i] / 32768.0f;
      recognizer.accept(samples.data(), count, false);
    }
    std::cout << "TRANSCRIPT:" << recognizer.accept(samples.data(), 0, true) << std::endl;
    return 0;
  } catch (const std::exception& error) {
    std::cerr << error.what() << std::endl;
    return 1;
  }
}
#endif
