#include "audio_import.h"

#include <propkey.h>
#include <propvarutil.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <algorithm>
#include <cstdint>
#include <string>
#include <vector>

#include "utils.h"

using Microsoft::WRL::ComPtr;
using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

// Une pochette plus lourde serait refusée côté Dart (10 Mo).
constexpr size_t kMaxCoverBytes = 10 * 1024 * 1024;

void PutText(IPropertyStore* store, const PROPERTYKEY& key, const char* name,
             EncodableMap* out) {
  PROPVARIANT value;
  PropVariantInit(&value);
  if (SUCCEEDED(store->GetValue(key, &value)) && value.vt != VT_EMPTY) {
    PWSTR text = nullptr;
    if (SUCCEEDED(PropVariantToStringAlloc(value, &text))) {
      (*out)[EncodableValue(name)] = EncodableValue(Utf8FromUtf16(text));
      ::CoTaskMemFree(text);
    }
  }
  PropVariantClear(&value);
}

// Nombre divisé par |divisor|, absent si Windows ne le connaît pas.
void PutNumber(IPropertyStore* store, const PROPERTYKEY& key, const char* name,
               ULONGLONG divisor, EncodableMap* out) {
  PROPVARIANT value;
  PropVariantInit(&value);
  ULONGLONG number = 0;
  if (SUCCEEDED(store->GetValue(key, &value)) && value.vt != VT_EMPTY &&
      SUCCEEDED(PropVariantToUInt64(value, &number)) && number > 0) {
    (*out)[EncodableValue(name)] =
        EncodableValue(static_cast<int64_t>(number / divisor));
  }
  PropVariantClear(&value);
}

void PutCover(IPropertyStore* store, EncodableMap* out) {
  PROPVARIANT value;
  PropVariantInit(&value);
  if (SUCCEEDED(store->GetValue(PKEY_ThumbnailStream, &value)) &&
      value.vt == VT_STREAM && value.pStream != nullptr) {
    std::vector<uint8_t> bytes;
    std::vector<uint8_t> buffer(64 * 1024);
    ULONG read = 0;
    while (SUCCEEDED(value.pStream->Read(
               buffer.data(), static_cast<ULONG>(buffer.size()), &read)) &&
           read > 0 && bytes.size() <= kMaxCoverBytes) {
      bytes.insert(bytes.end(), buffer.begin(), buffer.begin() + read);
    }
    // Pour un MP3, Windows laisse l'octet nul qui précède l'image.
    bytes.erase(bytes.begin(),
                std::find_if(bytes.begin(), bytes.end(),
                             [](uint8_t byte) { return byte != 0; }));
    if (!bytes.empty()) {
      (*out)[EncodableValue("cover")] = EncodableValue(std::move(bytes));
    }
  }
  PropVariantClear(&value);
}

}  // namespace

EncodableMap ReadAudioFile(const std::wstring& path) {
  EncodableMap out;
  out[EncodableValue("path")] = EncodableValue(Utf8FromUtf16(path.c_str()));
  out[EncodableValue("name")] = EncodableValue(
      Utf8FromUtf16(path.substr(path.find_last_of(L"\\/") + 1).c_str()));
  ComPtr<IPropertyStore> store;
  if (FAILED(::SHGetPropertyStoreFromParsingName(
          path.c_str(), nullptr, GPS_BESTEFFORT, IID_PPV_ARGS(&store)))) {
    return out;  // Sans métadonnées lisibles, le nom du fichier servira.
  }
  PutText(store.Get(), PKEY_Title, "title", &out);
  PutText(store.Get(), PKEY_Music_Artist, "artist", &out);
  PutText(store.Get(), PKEY_Music_AlbumTitle, "album", &out);
  PutText(store.Get(), PKEY_Media_Year, "year", &out);
  // Durée en centaines de nanosecondes.
  PutNumber(store.Get(), PKEY_Media_Duration, "durationMs", 10000, &out);
  PutNumber(store.Get(), PKEY_Audio_EncodingBitrate, "bitrate", 1, &out);
  PutCover(store.Get(), &out);
  return out;
}

EncodableValue PickAudioFiles(HWND owner) {
  ComPtr<IFileOpenDialog> dialog;
  if (FAILED(::CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog)))) {
    return EncodableValue();
  }
  const COMDLG_FILTERSPEC filter = {
      L"Musiques", L"*.mp3;*.m4a;*.aac;*.flac;*.wav;*.ogg;*.opus;*.wma"};
  DWORD options = 0;
  dialog->GetOptions(&options);
  dialog->SetOptions(options | FOS_ALLOWMULTISELECT | FOS_FORCEFILESYSTEM |
                     FOS_FILEMUSTEXIST);
  dialog->SetFileTypes(1, &filter);
  ComPtr<IShellItemArray> items;
  DWORD count = 0;
  if (FAILED(dialog->Show(owner)) || FAILED(dialog->GetResults(&items)) ||
      FAILED(items->GetCount(&count))) {
    return EncodableValue();  // Annulé.
  }
  EncodableList files;
  for (DWORD i = 0; i < count; i++) {
    ComPtr<IShellItem> item;
    PWSTR path = nullptr;
    if (SUCCEEDED(items->GetItemAt(i, &item)) &&
        SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &path))) {
      files.push_back(EncodableValue(ReadAudioFile(path)));
      ::CoTaskMemFree(path);
    } else {
      files.push_back(EncodableValue(EncodableMap()));
    }
  }
  return EncodableValue(files);
}
