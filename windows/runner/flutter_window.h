#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Canal méthode « anymusic/window » : expose getWorkArea (zone de
  // travail = écran moins barre des tâches) à Dart (retour 2026-10-26).
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;

  // Sous-classe de la fenêtre enfant Flutter : intercepte
  // WM_NCHITTEST pour renvoyer HTCAPTION sur la zone barre de titre
  // (haut ~48px, sauf les boutons) — permet le drag + snap Windows 11
  // (retour 2026-10-26). NE touche PAS à WM_NCCALCSIZE ni
  // WM_ERASEBKGND (causait des bandes sombres).
  HWND child_hwnd_ = nullptr;

  static LRESULT CALLBACK ChildSubclassProc(HWND window, UINT message,
                                             WPARAM wparam, LPARAM lparam,
                                             UINT_PTR subclass_id,
                                             DWORD_PTR ref_data);
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
