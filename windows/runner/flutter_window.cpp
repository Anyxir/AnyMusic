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

  // Sous-classe la fenêtre enfant Flutter pour intercepter
  // WM_NCHITTEST sur les bords (redimensionnement libre). Le parent
  // ne reçoit jamais WM_NCHITTEST car la fenêtre enfant couvre tout
  // le client (= fenêtre entière, WM_NCCALCSIZE → 0).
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

// Sous-classe de la fenêtre enfant Flutter : le parent ne reçoit
// jamais WM_NCHITTEST (la fenêtre enfant couvre tout le client =
// fenêtre entière), donc on intercepte le hit-test sur les bords
// directement dans la fenêtre enfant (redimensionnement libre).
//
// WM_NCCALCSIZE → 0 dans l'enfant aussi : la fenêtre enfant a
// WS_THICKFRAME par défaut, ce qui crée un cadre natif qui décale le
// contenu Flutter et produit des bandes sombres (bug 2026-10-26).
// WM_ERASEBKGND → 1 : Flutter peint chaque pixel, jamais d'effacement.
LRESULT CALLBACK FlutterWindow::ChildSubclassProc(HWND window, UINT message,
                                                    WPARAM wparam,
                                                    LPARAM lparam,
                                                    UINT_PTR subclass_id,
                                                    DWORD_PTR ref_data) {
  if (message == WM_NCCALCSIZE) {
    return 0;
  }
  if (message == WM_ERASEBKGND) {
    return 1;
  }
  if (message == WM_NCHITTEST) {
    RECT wr;
    ::GetWindowRect(window, &wr);
    const int border = 8;
    const int x = GET_X_LPARAM(lparam);
    const int y = GET_Y_LPARAM(lparam);
    const bool onLeft = x >= wr.left && x < wr.left + border;
    const bool onRight = x <= wr.right && x > wr.right - border;
    const bool onTop = y >= wr.top && y < wr.top + border;
    const bool onBottom = y <= wr.bottom && y > wr.bottom - border;
    if (onTop && onLeft) return HTTOPLEFT;
    if (onTop && onRight) return HTTOPRIGHT;
    if (onBottom && onLeft) return HTBOTTOMLEFT;
    if (onBottom && onRight) return HTBOTTOMRIGHT;
    if (onLeft) return HTLEFT;
    if (onRight) return HTRIGHT;
    if (onTop) return HTTOP;
    if (onBottom) return HTBOTTOM;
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

  // Zone non-cliente nulle : le client = la fenêtre entière. Sans ce
  // handler correct, chaque setBounds déclenche un WM_NCCALCSIZE qui
  // recalcule et redessine le cadre natif pendant l'animation.
  if (message == WM_NCCALCSIZE) {
    // wparam=TRUE → lparam = NCCALCSIZE_PARAMS, rgrc[0] = rect fenêtre
    // proposé. On retourne 0 sans retrait : le rect client = rect
    // fenêtre, aucune zone non-cliente.
    return 0;
  }

  // Flutter peint chaque pixel : ne jamais laisser Windows effacer le
  // fond (évite le flash blanc et les artefacts sur les bords).
  if (message == WM_ERASEBKGND) {
    return 1;
  }

  if (message == WM_NCHITTEST) {
    // Bordures de redimensionnement : 8px invisibles sur les bords de la
    // fenêtre. Le client occupe toute la fenêtre (WM_NCCALCSIZE → 0),
    // donc on fait un hit-test manuel sur le rect fenêtre. La zone des
    // 8px est bien en dehors de la barre de titre (y=Top+22 pour les
    // boutons), aucun conflit.
    RECT wr;
    ::GetWindowRect(hwnd, &wr);
    const int border = 8;
    const int x = GET_X_LPARAM(lparam);
    const int y = GET_Y_LPARAM(lparam);
    const bool onLeft = x >= wr.left && x < wr.left + border;
    const bool onRight = x <= wr.right && x > wr.right - border;
    const bool onTop = y >= wr.top && y < wr.top + border;
    const bool onBottom = y <= wr.bottom && y > wr.bottom - border;

    if (onTop && onLeft) return HTTOPLEFT;
    if (onTop && onRight) return HTTOPRIGHT;
    if (onBottom && onLeft) return HTBOTTOMLEFT;
    if (onBottom && onRight) return HTBOTTOMRIGHT;
    if (onLeft) return HTLEFT;
    if (onRight) return HTRIGHT;
    if (onTop) return HTTOP;
    if (onBottom) return HTBOTTOM;

    LRESULT hit = DefWindowProc(hwnd, message, wparam, lparam);
    switch (hit) {
      case HTCLOSE:
      case HTMINBUTTON:
      case HTMAXBUTTON:
      case HTCAPTION:
      case HTSYSMENU:
      case HTMENU:
      case HTHELP:
        return HTCLIENT;
      default:
        return hit;
    }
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
