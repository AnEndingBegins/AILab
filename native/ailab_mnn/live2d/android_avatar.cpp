#include <jni.h>
#include <GLES2/gl2.h>
#include <CubismFramework.hpp>
#include <ICubismAllocator.hpp>
#include <CubismModelSettingJson.hpp>
#include <Model/CubismUserModel.hpp>
#include <Rendering/OpenGL/CubismRenderer_OpenGLES2.hpp>
#include <Rendering/OpenGL/CubismOffscreenManager_OpenGLES2.hpp>
#include <Id/CubismIdManager.hpp>
#include <fstream>
#include <vector>
#include <memory>
#include <mutex>
#include <cmath>
#include <cstdlib>
#include <stdexcept>
#include <algorithm>
#include <cstring>
#include <android/log.h>
#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG
#include <stb_image.h>

using namespace Live2D::Cubism::Framework;
namespace {
std::mutex frameworkMutex;
int owners = 0;
std::string shaderDirectory;
CubismFramework::Option frameworkOptions{};
csmByte* loadShader(const std::string path, csmSizeInt* size) {
  *size = 0;
  const auto name = path.substr(path.find_last_of("/\\") + 1);
  std::ifstream input(shaderDirectory + "/" + name, std::ios::binary | std::ios::ate);
  if (!input || input.tellg() <= 0 || input.tellg() > 1024 * 1024) return nullptr;
  const auto length = static_cast<size_t>(input.tellg());
  auto bytes = static_cast<csmByte*>(std::malloc(length + 1));
  if (!bytes) return nullptr;
  input.seekg(0); input.read(reinterpret_cast<char*>(bytes), length);
  if (!input) { std::free(bytes); return nullptr; }
  bytes[length] = 0; *size = static_cast<csmSizeInt>(length);
  return bytes;
}
void releaseShader(csmByte* bytes) { std::free(bytes); }
void cubismLog(const char* message) { __android_log_write(ANDROID_LOG_INFO, "AILabCubism", message); }
class Allocator : public ICubismAllocator {
 public:
  void* Allocate(const csmSizeType n) override { return std::malloc(n); }
  void Deallocate(void* p) override { std::free(p); }
  void* AllocateAligned(const csmSizeType n, const csmUint32 a) override {
    void* p = nullptr; return posix_memalign(&p, a, n) == 0 ? p : nullptr;
  }
  void DeallocateAligned(void* p) override { std::free(p); }
} allocator;
std::vector<csmByte> readFile(const std::string& path) {
  std::ifstream file(path, std::ios::binary | std::ios::ate);
  if (!file || file.tellg() <= 0 || file.tellg() > 64 * 1024 * 1024) throw std::runtime_error("Missing or oversized avatar resource");
  std::vector<csmByte> bytes(static_cast<size_t>(file.tellg()));
  file.seekg(0); file.read(reinterpret_cast<char*>(bytes.data()), bytes.size());
  if (!file) throw std::runtime_error("Cannot read avatar resource");
  return bytes;
}
class Avatar : public CubismUserModel {
 public:
  std::string directory;
  std::unique_ptr<CubismModelSettingJson> setting;
  std::vector<GLuint> textures;
  float elapsed = 0;
  void load(const std::string& dir) {
    directory = dir;
    auto json = readFile(dir + "/Hiyori.model3.json");
    setting = std::make_unique<CubismModelSettingJson>(json.data(), json.size());
    auto moc = readFile(dir + "/" + setting->GetModelFileName());
    LoadModel(moc.data(), moc.size(), true);
    if (!GetModel()) throw std::runtime_error("Hiyori moc3 validation failed");
    if (std::string(setting->GetPhysicsFileName()).size()) {
      auto data = readFile(dir + "/" + setting->GetPhysicsFileName()); LoadPhysics(data.data(), data.size());
    }
    if (std::string(setting->GetPoseFileName()).size()) {
      auto data = readFile(dir + "/" + setting->GetPoseFileName()); LoadPose(data.data(), data.size());
    }
    CreateRenderer(1024, 1024);
    auto renderer = GetRenderer<Rendering::CubismRenderer_OpenGLES2>();
    renderer->IsPremultipliedAlpha(false);
    for (int i = 0; i < setting->GetTextureCount(); ++i) {
      auto data = readFile(dir + "/" + setting->GetTextureFileName(i));
      int width, height, channels;
      if (!stbi_info_from_memory(data.data(), data.size(), &width, &height, &channels) ||
          width <= 0 || height <= 0 || width > 4096 || height > 4096) {
        throw std::runtime_error("Invalid or oversized Hiyori texture");
      }
      auto pixels = stbi_load_from_memory(data.data(), data.size(), &width, &height, &channels, 4);
      if (!pixels) throw std::runtime_error("Cannot decode Hiyori texture");
      GLuint texture;
      glGenTextures(1, &texture); textures.push_back(texture);
      glBindTexture(GL_TEXTURE_2D, texture);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
      glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
      // Cubism r5 selects GL_LINEAR_MIPMAP_LINEAR during each drawable submission.
      glGenerateMipmap(GL_TEXTURE_2D);
      stbi_image_free(pixels);
      if (glGetError() != GL_NO_ERROR) throw std::runtime_error("Hiyori texture upload failed");
      renderer->BindTexture(i, texture);
    }
    GetModelMatrix()->SetPosition(0, 0);
    GetModel()->SaveParameters();
    motion("Idle", 0);
    int visibleDrawables = 0;
    int firstVisible = -1;
    for (int i = 0; i < GetModel()->GetDrawableCount(); ++i) {
      if (GetModel()->GetDrawableDynamicFlagIsVisible(i) && GetModel()->GetDrawableOpacity(i) > 0.001f) {
        if (firstVisible < 0) firstVisible = i;
        ++visibleDrawables;
      }
    }
    __android_log_print(ANDROID_LOG_INFO, "AILabAvatar", "modelLoaded textures=%d drawables=%d visible=%d firstVisible=%d canvas=%.3fx%.3f", static_cast<int>(textures.size()), GetModel()->GetDrawableCount(), visibleDrawables, firstVisible, GetModel()->GetCanvasWidth(), GetModel()->GetCanvasHeight());
  }
  void motion(const std::string& group, int index) {
    if (!setting || index < 0 || index >= setting->GetMotionCount(group.c_str())) return;
    auto bytes = readFile(directory + "/" + setting->GetMotionFileName(group.c_str(), index));
    auto value = LoadMotion(bytes.data(), bytes.size(), group.c_str(), nullptr, nullptr, setting.get(), group.c_str(), index);
    if (value) _motionManager->StartMotionPriority(value, true, 2);
  }
  void draw(int width, int height, float dt, float mouth, bool smile) {
    if (!GetModel()) return;
    elapsed += dt;
    GetModel()->LoadParameters();
    if (_motionManager->IsFinished()) motion("Idle", 0);
    _motionManager->UpdateMotion(GetModel(), dt);
    GetModel()->SaveParameters();
    if (_physics) _physics->Evaluate(GetModel(), dt);
    if (_pose) _pose->UpdateParameters(GetModel(), dt);
    auto ids = CubismFramework::GetIdManager();
    // Playback amplitude is applied after motion/physics so it cannot be overwritten.
    GetModel()->SetParameterValue(ids->GetId("ParamMouthOpenY"), mouth);
    GetModel()->SetParameterValue(ids->GetId("ParamMouthForm"), smile ? 1.0f : 0.0f);
    float blink = std::fmod(elapsed, 4.5f);
    if (blink < .16f) {
      float open = std::abs(blink - .08f) / .08f;
      GetModel()->SetParameterValue(ids->GetId("ParamEyeLOpen"), open);
      GetModel()->SetParameterValue(ids->GetId("ParamEyeROpen"), open);
    }
    GetModel()->Update();
    CubismMatrix44 projection;
    const float safeWidth = static_cast<float>(std::max(width, 1));
    const float safeHeight = static_cast<float>(std::max(height, 1));
    const float displayRatio = safeHeight / safeWidth;
    const float canvasRatio = GetModel()->GetCanvasHeight() / GetModel()->GetCanvasWidth();
    if (canvasRatio < displayRatio) {
      // Match the official Cubism Android sample: fit a wide canvas by width.
      GetModelMatrix()->SetWidth(2.0f);
      projection.Scale(1.0f, safeWidth / safeHeight);
    } else {
      // Fit a tall canvas by height and compensate the portrait viewport on X.
      GetModelMatrix()->SetHeight(2.0f);
      projection.Scale(safeHeight / safeWidth, 1.0f);
    }
    projection.MultiplyByMatrix(GetModelMatrix());
    auto renderer = GetRenderer<Rendering::CubismRenderer_OpenGLES2>();
    renderer->SetRenderTargetSize(std::max(width, 1), std::max(height, 1));
    renderer->SetMvpMatrix(&projection);
    renderer->DrawModel();
  }
  ~Avatar() override {
    DeleteRenderer();
    if (!textures.empty()) glDeleteTextures(textures.size(), textures.data());
  }
};
void endFramework() {
  if (--owners == 0) { CubismFramework::Dispose(); CubismFramework::CleanUp(); }
}
}
#define AVATAR_FN(name) Java_com_example_onnx_1mobile_1demo_digitalhuman_NativeAvatar_##name
extern "C" JNIEXPORT jlong JNICALL AVATAR_FN(create)(JNIEnv* env, jobject, jstring directory) {
  std::lock_guard<std::mutex> lock(frameworkMutex);
  const char* path = env->GetStringUTFChars(directory, nullptr);
  std::string dir(path); env->ReleaseStringUTFChars(directory, path);
  if (owners++ == 0) {
    shaderDirectory = dir + "/../FrameworkShaders";
    frameworkOptions.LoadFileFunction = loadShader;
    frameworkOptions.ReleaseBytesFunction = releaseShader;
    frameworkOptions.LogFunction = cubismLog;
    frameworkOptions.LoggingLevel = CubismFramework::Option::LogLevel_Warning;
    CubismFramework::StartUp(&allocator, &frameworkOptions); CubismFramework::Initialize();
  }
  auto avatar = std::make_unique<Avatar>();
  try {
    avatar->load(dir);
    return reinterpret_cast<jlong>(avatar.release());
  } catch (const std::exception& error) {
    __android_log_print(ANDROID_LOG_ERROR, "AILabAvatar", "Avatar initialization failed: %s", error.what());
    avatar.reset(); endFramework();
    env->ThrowNew(env->FindClass("java/lang/IllegalStateException"), error.what());
    return 0;
  }
}
extern "C" JNIEXPORT void JNICALL AVATAR_FN(draw)(JNIEnv*, jobject, jlong ptr, jint width, jint height, jfloat dt, jfloat mouth, jboolean smile) {
  std::lock_guard<std::mutex> lock(frameworkMutex);
  glViewport(0, 0, width, height);
  glClearColor(.96f, .97f, .98f, 1);
  glClear(GL_COLOR_BUFFER_BIT);
  if (ptr) reinterpret_cast<Avatar*>(ptr)->draw(width, height, std::clamp(dt, 0.0f, .05f), std::clamp(mouth, 0.0f, 1.0f), smile);
  GLenum error = glGetError();
  if (error != GL_NO_ERROR) __android_log_print(ANDROID_LOG_ERROR, "AILabAvatar", "drawGlError=0x%x size=%dx%d", error, width, height);
}
extern "C" JNIEXPORT void JNICALL AVATAR_FN(motion)(JNIEnv* env, jobject, jlong ptr, jstring group, jint index) {
  std::lock_guard<std::mutex> lock(frameworkMutex);
  if (!ptr) return;
  const char* chars = env->GetStringUTFChars(group, nullptr);
  std::string name(chars); env->ReleaseStringUTFChars(group, chars);
  try { reinterpret_cast<Avatar*>(ptr)->motion(name, index); } catch (...) { }
}
extern "C" JNIEXPORT void JNICALL AVATAR_FN(release)(JNIEnv*, jobject, jlong ptr) {
  std::lock_guard<std::mutex> lock(frameworkMutex);
  if (!ptr) return;
  delete reinterpret_cast<Avatar*>(ptr); endFramework();
}
