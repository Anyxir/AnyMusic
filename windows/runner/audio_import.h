#ifndef RUNNER_AUDIO_IMPORT_H_
#define RUNNER_AUDIO_IMPORT_H_

#include <flutter/encodable_value.h>
#include <windows.h>

#include <string>

// Ouvre le sélecteur de fichiers de Windows et lit les métadonnées des
// musiques choisies. Nul si l'utilisateur annule. Mêmes clés que
// `AudioImport.kt`, sans l'empreinte (calculée côté Dart).
flutter::EncodableValue PickAudioFiles(HWND owner);

// Chemin, nom et métadonnées d'un fichier audio.
flutter::EncodableMap ReadAudioFile(const std::wstring& path);

#endif  // RUNNER_AUDIO_IMPORT_H_
