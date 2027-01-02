#include "audio_reverb.h"

#include <windows.h>

#include <audioclient.h>
#include <mmdeviceapi.h>
#include <mmreg.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <mutex>

namespace {

enum class Sample { kUnknown, kFloat32, kInt16, kInt32 };

struct Format {
  Sample sample = Sample::kUnknown;
  int channels = 0;
  int rate = 0;
};

using InitializeFn = HRESULT(STDMETHODCALLTYPE*)(IAudioClient*,
                                                 AUDCLNT_SHAREMODE, DWORD,
                                                 REFERENCE_TIME, REFERENCE_TIME,
                                                 const WAVEFORMATEX*, LPCGUID);
using GetServiceFn = HRESULT(STDMETHODCALLTYPE*)(IAudioClient*, REFIID, void**);
using GetBufferFn = HRESULT(STDMETHODCALLTYPE*)(IAudioRenderClient*, UINT32,
                                                BYTE**);
using ReleaseBufferFn = HRESULT(STDMETHODCALLTYPE*)(IAudioRenderClient*, UINT32,
                                                    DWORD);

InitializeFn real_initialize = nullptr;
GetServiceFn real_get_service = nullptr;
GetBufferFn real_get_buffer = nullptr;
ReleaseBufferFn real_release_buffer = nullptr;

std::atomic<float> wanted_level{0};

// Une seule sortie compte : la dernière ouverte, celle de la musique.
std::mutex lock;
IAudioClient* client = nullptr;
Format client_format;
IAudioRenderClient* render = nullptr;
Format format;
BYTE* buffer = nullptr;
Reverb reverb;

Format Describe(const WAVEFORMATEX* wave) {
  Format result;
  if (!wave) return result;
  WORD tag = wave->wFormatTag;
  if (tag == WAVE_FORMAT_EXTENSIBLE &&
      wave->cbSize >= sizeof(WAVEFORMATEXTENSIBLE) - sizeof(WAVEFORMATEX)) {
    // Les sous-formats PCM et flottant commencent par leur étiquette.
    tag = static_cast<WORD>(
        reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(wave)->SubFormat.Data1);
  }
  const int bits = wave->wBitsPerSample;
  if (wave->nChannels == 0 ||
      wave->nBlockAlign != wave->nChannels * bits / 8) {
    return result;
  }
  if (tag == WAVE_FORMAT_IEEE_FLOAT && bits == 32) {
    result.sample = Sample::kFloat32;
  } else if (tag == WAVE_FORMAT_PCM && bits == 16) {
    result.sample = Sample::kInt16;
  } else if (tag == WAVE_FORMAT_PCM && bits == 32) {
    result.sample = Sample::kInt32;
  }
  result.channels = wave->nChannels;
  result.rate = static_cast<int>(wave->nSamplesPerSec);
  return result;
}

HRESULT STDMETHODCALLTYPE HookInitialize(IAudioClient* self,
                                         AUDCLNT_SHAREMODE mode, DWORD flags,
                                         REFERENCE_TIME duration,
                                         REFERENCE_TIME period,
                                         const WAVEFORMATEX* wave,
                                         LPCGUID session) {
  const HRESULT hr =
      real_initialize(self, mode, flags, duration, period, wave, session);
  if (SUCCEEDED(hr)) {
    std::lock_guard<std::mutex> guard(lock);
    client = self;
    client_format = Describe(wave);
  }
  return hr;
}

HRESULT STDMETHODCALLTYPE HookGetBuffer(IAudioRenderClient* self, UINT32 frames,
                                        BYTE** data) {
  const HRESULT hr = real_get_buffer(self, frames, data);
  std::lock_guard<std::mutex> guard(lock);
  if (self == render) buffer = SUCCEEDED(hr) && data ? *data : nullptr;
  return hr;
}

HRESULT STDMETHODCALLTYPE HookReleaseBuffer(IAudioRenderClient* self,
                                            UINT32 frames, DWORD flags) {
  {
    std::lock_guard<std::mutex> guard(lock);
    if (self == render && buffer) {
      const int count = static_cast<int>(frames);
      const float level = wanted_level.load();
      if (!(flags & AUDCLNT_BUFFERFLAGS_SILENT) && count > 0) {
        if (format.sample == Sample::kFloat32) {
          float* data = reinterpret_cast<float*>(buffer);
          reverb.Process(data, format.channels > 1 ? data + 1 : nullptr,
                         format.channels, count, level);
        } else if (format.sample == Sample::kInt16) {
          reverb.ProcessIntegers(reinterpret_cast<int16_t*>(buffer),
                                 format.channels, count, level, 32768.0f);
        } else if (format.sample == Sample::kInt32) {
          reverb.ProcessIntegers(reinterpret_cast<int32_t*>(buffer),
                                 format.channels, count, level, 2147483648.0f);
        }
      }
      buffer = nullptr;
    }
  }
  return real_release_buffer(self, frames, flags);
}

bool Patch(void** slot, void* replacement) {
  DWORD before;
  if (!::VirtualProtect(slot, sizeof(void*), PAGE_READWRITE, &before)) {
    return false;
  }
  ::InterlockedExchangePointer(slot, replacement);
  ::VirtualProtect(slot, sizeof(void*), before, &before);
  return true;
}

HRESULT STDMETHODCALLTYPE HookGetService(IAudioClient* self, REFIID iid,
                                         void** service) {
  const HRESULT hr = real_get_service(self, iid, service);
  if (FAILED(hr) || !service || !*service ||
      !::IsEqualIID(iid, __uuidof(IAudioRenderClient))) {
    return hr;
  }
  std::lock_guard<std::mutex> guard(lock);
  if (self != client) return hr;
  auto* found = static_cast<IAudioRenderClient*>(*service);
  void** table = *reinterpret_cast<void***>(found);
  if (!real_get_buffer) {
    real_get_buffer = reinterpret_cast<GetBufferFn>(table[3]);
    real_release_buffer = reinterpret_cast<ReleaseBufferFn>(table[4]);
    if (!Patch(&table[3], &HookGetBuffer) ||
        !Patch(&table[4], &HookReleaseBuffer)) {
      return hr;
    }
  }
  render = found;
  format = client_format;
  buffer = nullptr;
  reverb.Prepare(format.rate);
  return hr;
}

// Les méthodes d'IAudioClient sont communes à toute l'app : un client
// quelconque suffit pour les trouver.
bool Install() {
  if (real_initialize) return true;
  IMMDeviceEnumerator* devices = nullptr;
  IMMDevice* device = nullptr;
  IAudioClient* any = nullptr;
  if (SUCCEEDED(::CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                   CLSCTX_ALL, IID_PPV_ARGS(&devices)))) {
    if (SUCCEEDED(devices->GetDefaultAudioEndpoint(eRender, eConsole,
                                                   &device))) {
      device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                       reinterpret_cast<void**>(&any));
      device->Release();
    }
    devices->Release();
  }
  if (!any) return false;
  void** table = *reinterpret_cast<void***>(any);
  real_get_service = reinterpret_cast<GetServiceFn>(table[14]);
  const auto initialize = reinterpret_cast<InitializeFn>(table[3]);
  real_initialize = initialize;
  const bool done =
      Patch(&table[14], &HookGetService) && Patch(&table[3], &HookInitialize);
  any->Release();
  return done;
}

}  // namespace

bool SetAudioReverb(float level) {
  if (level > 0 && !Install()) return false;
  wanted_level = std::clamp(level, 0.0f, 1.0f);
  return true;
}
