#pragma once
#include <atomic>
#include <functional>
#include <mutex>
#include <string>
#include <vector>
namespace MNN { namespace Transformer { class Llm; } }

namespace ailab {
// The only class allowed to know the MNN Pocket API. Keep UI and audio out.
class MnnPocketEngine {
 public:
  using TokenCallback = std::function<void(const std::string&)>;
  bool initialize(const std::string& model_dir, std::string* error);
  bool generate(const std::string& prompt, TokenCallback on_token, std::string* error);
  void prepare();
  void setHistory(std::vector<std::pair<std::string, std::string>> history);
  void interrupt();
  void dispose();
 private:
  std::atomic_bool stop_{false};
  std::mutex mutex_;
  MNN::Transformer::Llm* llm_ = nullptr;
  std::vector<std::pair<std::string, std::string>> history_;
};
}
