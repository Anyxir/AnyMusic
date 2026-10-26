#include "flutter_window.h"

#include <commctrl.h>
#include <windowsx.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // Sous-classe la fenêtre enfant Flutter : renvoie HTCAPTION sur la
  // zone barre de titre (haut ~48px, sauf les boutons) pour permettre
  // le drag + snap Windows 11. NE touche pas à WM_NCCALCSIZE ni
  // WM_ERASEBKGND (causait des bandes sombres — bug T14/T15).
  child_hwnd_ = flutter_controller_->view()->GetNativeWindow();
  ::SetWindowSubclass(child_hwnd_, &FlutterWindow::ChildSubclassProc, 1, 0);

  // Canal « anymusic/window » : expose getWorkArea à Dart. La zone de
  // travail = écran moins barre des tâches — sans elle, agrandir
  // masquait la barre des tâches (retour 2026-10-26).
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "anymusic/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "getWorkArea") {
          RECT work_area;
          if (::SystemParametersInfo(SPI_GETWORKAREA, 0, &work_area, 0)) {
            flutter::EncodableMap map;
            map[flutter::EncodableValue("left")] =
                flutter::EncodableValue(work_area.left);
            map[flutter::EncodableValue("top")] =
                flutter::EncodableValue(work_area.top);
            map[flutter::EncodableValue("right")] =
                flutter::EncodableValue(work_area.right);
            map[flutter::EncodableValue("bottom")] =
                flutter::EncodableValue(work_area.bottom);
            result->Success(flutter::EncodableValue(map));
          } else {
            result->Error("WORK_AREA", "SystemParametersInfo a echoue");
          }
        } else {
          result->NotImplemented();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  // Retire la sous-classe de la fenêtre enfant avant de détruire le
  // contrôleur (évite un crash si Windows envoie des messages après).
  if (child_hwnd_) {
    ::RemoveWindowSubclass(child_hwnd_, &FlutterWindow::ChildSubclassProc, 1);
    child_hwnd_ = nullptr;
  }

  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

// Sous-classe minimale de la fenêtre enfant Flutter : intercepte
// UNIQUEMENT WM_NCHITTEST pour renvoyer HTCAPTION sur la zone barre
// de titre (haut ~48px, sauf les boutons) — permet le drag + snap
// Windows 11 (retour 2026-10-26).
//
// NE touche PAS à WM_NCCALCSIZE ni WM_ERASEBKGND : causerait des
// bandes sombres (bug T14/T15). Tous les autres messages passent à
// DefSubclassProc → traitement Flutter natif.
LRESULT CALLBACK FlutterWindow::ChildSubclassProc(HWND window, UINT message,
                                                    WPARAM wparam,
                                                    LPARAM lparam,
                                                    UINT_PTR subclass_id,
                                                    DWORD_PTR ref_data) {
  if (message == WM_NCHITTEST) {
    POINT pt = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
    ::ScreenToClient(window, &pt);
    RECT rc;
    ::GetClientRect(window, &rc);

    // Zone barre de titre : haut 48px, sauf la zone des boutons
    // (droite 130px : minimiser Right-110, agrandir Right-66,
    // fermer Right-22). Le reste → HTCAPTION pour drag + snap.
    const int title_bar_height = 48;
    const int buttons_zone = 130;
    if (pt.y < title_bar_height && pt.x < rc.right - buttons_zone) {
      return HTCAPTION;
    }
  }
  return ::DefSubclassProc(window, message, wparam, lparam);
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  // Handlers de fenêtre frameless AVANT l'interception du contrôleur
  // Flutter : sinon HandleTopLevelWindowProc gère WM_NCCALCSIZE en
  // réservant de l'espace pour le cadre natif → bordure blanche au
  // lancement et couches fantômes après agrandir/restaurer (bug
  // 2026-10-26).

  // Zone non-cliente réduite aux seules bordures de redimensionnement
  // invisibles : le cadre natif Windows (WS_THICKFRAME) gère le
  // redimensionnement nativement — aucun subclass nécessaire. La barre
  // de titre native est supprimée (WS_CAPTION retiré à la création).
  if (message == WM_NCCALCSIZE) {
    if (wparam == TRUE) {
      auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
      // SM_CXFRAME + SM_CXPADDEDBORDER = largeur totale de la bordure
      // de redimensionnement (8px sur Windows 10/11).
      const int frame =
          ::GetSystemMetrics(SM_CXFRAME) + ::GetSystemMetrics(SM_CXPADDEDBORDER);
      params->rgrc[0].left += frame;
      params->rgrc[0].top += frame;
      params->rgrc[0].right -= frame;
      params->rgrc[0].bottom -= frame;
    }
    return 0;
  }

  // Flutter peint chaque pixel : ne jamais laisser Windows effacer le
  // fond (évite le flash blanc et les artefacts sur les bords).
  if (message == WM_ERASEBKGND) {
    return 1;
  }

  // Peint la bordure non-cliente (8px réservés par WM_NCCALCSIZE) en
  // sombre. Sans cela, Windows peint en blanc par défaut → bordure
  // blanche + artefacts après redimensionnement (retour 2026-10-26).
  if (message == WM_NCPAINT) {
    HDC hdc = ::GetWindowDC(hwnd);
    if (hdc) {
      RECT wr;
      ::GetWindowRect(hwnd, &wr);
      const int frame =
          ::GetSystemMetrics(SM_CXFRAME) + ::GetSystemMetrics(SM_CXPADDEDBORDER);
      const int w = wr.right - wr.left;
      const int h = wr.bottom - wr.top;
      HBRUSH brush = ::CreateSolidBrush(RGB(18, 18, 18));
      RECT border;
      border = {0, 0, w, frame}; ::FillRect(hdc, &border, brush);
      border = {0, h - frame, w, h}; ::FillRect(hdc, &border, brush);
      border = {0, 0, frame, h}; ::FillRect(hdc, &border, brush);
      border = {w - frame, 0, w, h}; ::FillRect(hdc, &border, brush);
      ::DeleteObject(brush);
      ::ReleaseDC(hwnd, hdc);
    }
    return 0;
  }

  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
