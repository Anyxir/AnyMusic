// Réverbération sous Android : notre mpv n'a pas de filtre d'écho et les
// effets du système ne s'attachent pas à sa sortie OpenSL ES. On s'insère donc
// dans cette sortie, pour cette app seulement, comme sous Windows
// (`windows/runner/audio_reverb.cpp`).
#include <SLES/OpenSLES.h>
#include <SLES/OpenSLES_Android.h>
#include <android/log.h>
#include <sys/mman.h>
#include <unistd.h>

#include <atomic>
#include <cstdint>
#include <mutex>

#include "../../../../../native/reverb.h"

namespace {

#define LOG(...) __android_log_print(ANDROID_LOG_INFO, "anymusic", __VA_ARGS__)

using CreatePlayerFn = decltype(SLEngineItf_::CreateAudioPlayer);
using EnqueueFn = decltype(SLBufferQueueItf_::Enqueue);

CreatePlayerFn real_create_player = nullptr;
EnqueueFn real_enqueue = nullptr;

std::atomic<float> wanted_level{0};

enum class Sample { kUnknown, kFloat32, kInt16, kInt32 };

// Une seule sortie compte : la dernière ouverte, celle de la musique.
std::mutex lock;
Sample sample = Sample::kUnknown;
int channels = 0;
Reverb reverb;

void Describe(const SLDataSource* source) {
  sample = Sample::kUnknown;
  if (!source || !source->pFormat) return;
  const auto* pcm = static_cast<const SLDataFormat_PCM*>(source->pFormat);
  const SLuint32 bits = pcm->containerSize;
  if (pcm->formatType == SL_ANDROID_DATAFORMAT_PCM_EX) {
    const auto* ex =
        static_cast<const SLAndroidDataFormat_PCM_EX*>(source->pFormat);
    if (ex->representation == SL_ANDROID_PCM_REPRESENTATION_FLOAT &&
        bits == 32) {
      sample = Sample::kFloat32;
    } else if (ex->representation != SL_ANDROID_PCM_REPRESENTATION_SIGNED_INT) {
      return;
    }
  } else if (pcm->formatType != SL_DATAFORMAT_PCM) {
    return;
  }
  if (sample == Sample::kUnknown) {
    if (bits == 16) sample = Sample::kInt16;
    if (bits == 32) sample = Sample::kInt32;
  }
  channels = static_cast<int>(pcm->numChannels);
  if (channels < 1) sample = Sample::kUnknown;
  // La fréquence est donnée en millihertz.
  reverb.Prepare(static_cast<int>(pcm->samplesPerSec / 1000));
}

SLresult HookCreatePlayer(SLEngineItf self, SLObjectItf* player,
                          SLDataSource* source, SLDataSink* sink,
                          SLuint32 count, const SLInterfaceID* ids,
                          const SLboolean* required) {
  const SLresult result =
      real_create_player(self, player, source, sink, count, ids, required);
  if (result == SL_RESULT_SUCCESS) {
    std::lock_guard<std::mutex> guard(lock);
    Describe(source);
    LOG("sortie son : format %d, %d voies", static_cast<int>(sample), channels);
  }
  return result;
}

SLresult HookEnqueue(SLBufferQueueItf self, const void* buffer, SLuint32 size) {
  if (buffer && size > 0) {
    std::lock_guard<std::mutex> guard(lock);
    const float level = wanted_level.load();
    // mpv remplit ce tampon juste avant et ne le relit jamais.
    void* data = const_cast<void*>(buffer);
    if (sample == Sample::kFloat32) {
      auto* s = static_cast<float*>(data);
      reverb.Process(s, channels > 1 ? s + 1 : nullptr, channels,
                     static_cast<int>(size / (4 * channels)), level);
    } else if (sample == Sample::kInt16) {
      reverb.ProcessIntegers(static_cast<int16_t*>(data), channels,
                             static_cast<int>(size / (2 * channels)), level,
                             32768.0f);
    } else if (sample == Sample::kInt32) {
      reverb.ProcessIntegers(static_cast<int32_t*>(data), channels,
                             static_cast<int>(size / (4 * channels)), level,
                             2147483648.0f);
    }
  }
  return real_enqueue(self, buffer, size);
}

// Remplace une entrée d'une table de fonctions d'OpenSL ES, en lecture seule.
template <typename Fn>
bool Patch(const Fn* slot, Fn replacement) {
  const auto page = static_cast<uintptr_t>(sysconf(_SC_PAGESIZE));
  const uintptr_t start = reinterpret_cast<uintptr_t>(slot) & ~(page - 1);
  if (mprotect(reinterpret_cast<void*>(start), page, PROT_READ | PROT_WRITE)) {
    return false;
  }
  __atomic_store_n(const_cast<Fn*>(slot), replacement, __ATOMIC_SEQ_CST);
  mprotect(reinterpret_cast<void*>(start), page, PROT_READ);
  return true;
}

// Les tables sont communes à toute l'app : une sortie muette, aussitôt
// fermée, suffit pour les trouver.
bool Install() {
  SLObjectItf engine_object = nullptr;
  SLObjectItf mix = nullptr;
  SLObjectItf player = nullptr;
  SLEngineItf engine = nullptr;
  SLBufferQueueItf queue = nullptr;

  auto open = [&]() -> bool {
    if (slCreateEngine(&engine_object, 0, nullptr, 0, nullptr, nullptr)) {
      return false;
    }
    if ((*engine_object)->Realize(engine_object, SL_BOOLEAN_FALSE) ||
        (*engine_object)->GetInterface(engine_object, SL_IID_ENGINE, &engine) ||
        (*engine)->CreateOutputMix(engine, &mix, 0, nullptr, nullptr) ||
        (*mix)->Realize(mix, SL_BOOLEAN_FALSE)) {
      return false;
    }
    SLDataLocator_AndroidSimpleBufferQueue from = {
        SL_DATALOCATOR_ANDROIDSIMPLEBUFFERQUEUE, 1};
    SLDataFormat_PCM format = {
        SL_DATAFORMAT_PCM,
        2,
        SL_SAMPLINGRATE_48,
        SL_PCMSAMPLEFORMAT_FIXED_16,
        SL_PCMSAMPLEFORMAT_FIXED_16,
        SL_SPEAKER_FRONT_LEFT | SL_SPEAKER_FRONT_RIGHT,
        SL_BYTEORDER_LITTLEENDIAN};
    SLDataLocator_OutputMix to = {SL_DATALOCATOR_OUTPUTMIX, mix};
    SLDataSource source = {&from, &format};
    SLDataSink sink = {&to, nullptr};
    // La même interface que mpv : sa table est donc la bonne.
    const SLInterfaceID ids[] = {SL_IID_BUFFERQUEUE};
    const SLboolean required[] = {SL_BOOLEAN_TRUE};
    return !(*engine)->CreateAudioPlayer(engine, &player, &source, &sink, 1,
                                         ids, required) &&
           !(*player)->Realize(player, SL_BOOLEAN_FALSE) &&
           !(*player)->GetInterface(player, SL_IID_BUFFERQUEUE, &queue);
  };

  bool done = false;
  if (open()) {
    real_create_player = (*engine)->CreateAudioPlayer;
    real_enqueue = (*queue)->Enqueue;
    done = Patch(&(*queue)->Enqueue, &HookEnqueue) &&
           Patch(&(*engine)->CreateAudioPlayer, &HookCreatePlayer);
  }
  if (player) (*player)->Destroy(player);
  if (mix) (*mix)->Destroy(mix);
  if (engine_object) (*engine_object)->Destroy(engine_object);
  LOG("réverbération : %s", done ? "prête" : "sortie son inaccessible");
  return done;
}

}  // namespace

// À appeler avant que mpv n'ouvre le son : certains appareils n'acceptent
// qu'un moteur OpenSL ES à la fois. Renvoie 1 si la réverbération est prête.
extern "C" __attribute__((visibility("default"))) int32_t
anymusic_reverb_install() {
  static const bool done = Install();
  return done ? 1 : 0;
}

extern "C" __attribute__((visibility("default"))) void anymusic_reverb_set(
    float level) {
  wanted_level = std::min(std::max(level, 0.0f), 1.0f);
}
