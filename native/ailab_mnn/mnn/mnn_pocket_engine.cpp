#include "mnn_pocket_engine.h"
#include "llm/llm.hpp"
#include <fstream>
#include <sstream>

namespace ailab {
bool MnnPocketEngine::initialize(const std::string& dir, std::string* error) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (llm_) { MNN::Transformer::Llm::destroy(llm_); llm_ = nullptr; }
  for (const auto* name : {"config.json", "llm.mnn", "llm.mnn.weight", "llm_config.json", "tokenizer.mtok"}) {
    if (!std::ifstream(dir + "/" + name).good()) {
      if (error) *error = std::string("Missing Pocket file: ") + name;
      return false;
    }
  }
  llm_ = MNN::Transformer::Llm::createLLM(dir + "/config.json");
  if (!llm_) { if (error) *error = "Pocket createLLM failed"; return false; }
  llm_->set_config(R"({"backend_type":"cpu","thread_num":2,"precision":"low","memory":"low","reuse_kv":false,"max_new_tokens":160})");
  if (!llm_->load()) {
    MNN::Transformer::Llm::destroy(llm_); llm_ = nullptr;
    if (error) *error = "Pocket load failed; check model export and available RAM";
    return false;
  }
  return true;
}
void MnnPocketEngine::prepare() { stop_.store(false); }
void MnnPocketEngine::setHistory(std::vector<std::pair<std::string, std::string>> history) {
  history_ = std::move(history);
}
bool MnnPocketEngine::generate(const std::string& prompt, TokenCallback on_token, std::string* error) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!llm_ || prompt.empty()) { if (error) *error = "Pocket not loaded or empty prompt"; return false; }
  if (stop_.load()) return false;
  llm_->reset();
  MNN::Transformer::ChatMessages chat{{"system", "你是离线语音助手，请用简短的中文自然回答。无法获取实时信息时直接说明。"}};
  chat.insert(chat.end(), history_.begin(), history_.end());
  chat.emplace_back("user", prompt);
  // Bound the actual tokenizer output, including chat template, before prefill.
  while (llm_->tokenizer_encode(llm_->apply_chat_template(chat)).size() > 768 && chat.size() > 2) {
    chat.erase(chat.begin() + 1, chat.begin() + std::min<size_t>(3, chat.size() - 1));
  }
  if (llm_->tokenizer_encode(llm_->apply_chat_template(chat)).size() > 768) {
    if (error) *error = "Input exceeds the 768 token context budget";
    return false;
  }
  std::ostringstream output;
  llm_->response(chat, &output, "", 0);
  using Status = MNN::Transformer::LlmStatus;
  for (int i = 0; i < 160 && !stop_.load(); ++i) {
    const auto* ctx = llm_->getContext();
    if (ctx->status == Status::MAX_TOKENS_FINISHED) {
      const_cast<MNN::Transformer::LlmContext*>(ctx)->status = Status::RUNNING;
    }
    llm_->generate(1);
    if (llm_->getContext()->status == Status::INTERNAL_ERROR || llm_->getContext()->status == Status::TIMEOUT) {
      if (error) *error = "Pocket inference failed";
      return false;
    }
    on_token(llm_->getContext()->generate_str);
    if (llm_->stoped()) break;
  }
  return !stop_.load();
}
void MnnPocketEngine::interrupt() { stop_.store(true); }
void MnnPocketEngine::dispose() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (llm_) MNN::Transformer::Llm::destroy(llm_);
  llm_ = nullptr;
  history_.clear();
}
}
