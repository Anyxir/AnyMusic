#include "flutter_window.h"

#include <commctrl.h>
#include <objbase.h>
#include <windowsx.h>

#include <cstdint>
#include <cstring>
#include <functional>
#include <memory>
#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"

namespace {

// Identifiants des boutons du mini-lecteur ThumbBar. WM_COMMAND renvoie
// LOWORD(wparam) = identifiant ; on relaie ensuite à Dart.
constexpr int kThumbButtonPrev = 1;
constexpr int kThumbButtonPlayPause = 2;
constexpr int kThumbButtonNext = 3;

// Crée une icône 32×32 ARGB : un glyphe blanc dessiné par [draw] sur fond
// transparent. GDI n'écrit pas l'alpha → post-traitement : tout pixel de
// couleur devient opaque (les bords restent nets, sans antialiasing).
HICON CreateThumbIcon(const std::function<void(HDC)>& draw) {
  const int size = 32;
  HDC screen_dc = ::GetDC(nullptr);
  HDC mem_dc = ::CreateCompatibleDC(screen_dc);
  BITMAPV5HEADER header = {};
  header.bV5Size = sizeof(header);
  header.bV5Width = size;
  header.bV5Height = -size;  // top-down
  header.bV5Planes = 1;
  header.bV5BitCount = 32;
  header.bV5Compression = BI_RGB;
  void* bits = nullptr;
  HBITMAP color = ::CreateDIBSection(
      screen_dc, reinterpret_cast<BITMAPINFO*>(&header), DIB_RGB_COLORS, &bits,
      nullptr, 0);
  if (!color || !bits) {
    if (color) ::DeleteObject(color);
    ::DeleteDC(mem_dc);
    ::ReleaseDC(nullptr, screen_dc);
    return nullptr;
  }
  HBITMAP old = static_cast<HBITMAP>(::SelectObject(mem_dc, color));
  std::memset(bits, 0, size * size * 4);  // fond transparent
  draw(mem_dc);
  ::GdiFlush();
  // Post-traitement alpha : un pixel coloré devient opaque.
  auto* px = static_cast<uint8_t*>(bits);
  for (int i = 0; i < size * size; ++i) {
    uint8_t* p = px + i * 4;  // BGRA
    if (p[0] | p[1] | p[2]) p[3] = 255;
  }
  // Masque monochrome vide : la transparence est portée par l'alpha.
  HBITMAP mask = ::CreateBitmap(size, size, 1, 1, nullptr);
  ICONINFO info = {};
  info.fIcon = TRUE;
  info.hbmColor = color;
  info.hbmMask = mask;
  HICON icon = ::CreateIconIndirect(&info);
  ::SelectObject(mem_dc, old);
  ::DeleteObject(color);
  ::DeleteObject(mask);
  ::DeleteDC(mem_dc);
  ::ReleaseDC(nullptr, screen_dc);
  return icon;
}

// Sélectionne un pinceau + un crayon blancs (le contour compte comme du
// glyphe, sinon les bords des polygones seraient transparents).
struct WhiteGdi {
  explicit WhiteGdi(HDC dc) : dc(dc) {
    brush = ::CreateSolidBrush(RGB(255, 255, 255));
    pen = ::CreatePen(PS_SOLID, 1, RGB(255, 255, 255));
    old_brush = static_cast<HBRUSH>(::SelectObject(dc, brush));
    old_pen = static_cast<HPEN>(::SelectObject(dc, pen));
  }
  ~WhiteGdi() {
    ::SelectObject(dc, old_pen);
    ::SelectObject(dc, old_brush);
    ::DeleteObject(pen);
    ::DeleteObject(brush);
  }
  HDC dc;
  HBRUSH brush;
  HPEN pen;
  HBRUSH old_brush;
  HPEN old_pen;
};

void DrawPlay(HDC dc) {
  WhiteGdi g(dc);
  POINT tri[] = {{10, 7}, {10, 25}, {26, 16}};
  ::Polygon(dc, tri, 3);
}

void DrawPause(HDC dc) {
  WhiteGdi g(dc);
  RECT a = {10, 7, 14, 25};
  RECT b = {18, 7, 22, 25};
  ::FillRect(dc, &a, g.brush);
  ::FillRect(dc, &b, g.brush);
}

void DrawNext(HDC dc) {
  WhiteGdi g(dc);
  POINT tri[] = {{8, 7}, {8, 25}, {21, 16}};
  ::Polygon(dc, tri, 3);
  RECT bar = {23, 7, 26, 25};
  ::FillRect(dc, &bar, g.brush);
}

void DrawPrev(HDC dc) {
  WhiteGdi g(dc);
  POINT tri[] = {{22, 7}, {22, 25}, {9, 16}};
  ::Polygon(dc, tri, 3);
  RECT bar = {6, 7, 9, 25};
  ::FillRect(dc, &bar, g.brush);
}

}  // namespace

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
  // masquait la barre des tâches (retour 2026-10-26). Et le mini-lecteur
  // de la barre des tâches : setTaskbarNowPlaying / clearTaskbarNowPlaying
  // posent les boutons ThumbBar + le titre de la fenêtre.
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "anymusic/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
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
        } else if (call.method_name() == "setTaskbarNowPlaying") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          std::string title;
          std::string artist;
          bool playing = false;
          if (args) {
            const auto& map = *args;
            const auto title_it = map.find(flutter::EncodableValue("title"));
            if (title_it != map.end()) {
              const auto* text = std::get_if<std::string>(&title_it->second);
              if (text) title = *text;
            }
            const auto artist_it = map.find(flutter::EncodableValue("artist"));
            if (artist_it != map.end()) {
              const auto* text = std::get_if<std::string>(&artist_it->second);
              if (text) artist = *text;
            }
            const auto playing_it = map.find(flutter::EncodableValue("playing"));
            if (playing_it != map.end()) {
              const auto* flag = std::get_if<bool>(&playing_it->second);
              if (flag) playing = *flag;
            }
          }
          UpdateThumbNowPlaying(title, artist, playing);
          result->Success();
        } else if (call.method_name() == "clearTaskbarNowPlaying") {
          ClearThumbNowPlaying();
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
    // Mini-lecteur toujours présent (retour 2026-10-26) : les boutons
    // ThumbBar sont posés dès le premier frame, AVANT tout morceau — le
    // mini-lecteur n'attend plus une lecture pour exister. Appelé ici et
    // non dans OnCreate : ThumbBarAddButtons exige une fenêtre associée à
    // un bouton de barre des tâches (donc déjà montrée). Idempotent — un
    // éventuel second appel depuis UpdateThumbNowPlaying est sans effet.
    this->EnsureThumbBar();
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

  // Libère les ressources du mini-lecteur barre des tâches (COM + icônes)
  // avant de détruire la fenêtre.
  if (taskbar_list_) {
    taskbar_list_->Release();
    taskbar_list_ = nullptr;
  }
  if (icon_prev_) {
    ::DestroyIcon(icon_prev_);
    icon_prev_ = nullptr;
  }
  if (icon_play_) {
    ::DestroyIcon(icon_play_);
    icon_play_ = nullptr;
  }
  if (icon_pause_) {
    ::DestroyIcon(icon_pause_);
    icon_pause_ = nullptr;
  }
  if (icon_next_) {
    ::DestroyIcon(icon_next_);
    icon_next_ = nullptr;
  }

  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

// Mini-lecteur barre des tâches : pose les boutons ThumbBar (précédent /
// play-pause / suivant) via ITaskbarList3. Idempotent — échoue en silence
// si la plateforme refuse (ITaskbarList3 absent, hôte sans barre des
// tâches) : la barre est un effet de bord, jamais une condition de
// lecture.
void FlutterWindow::EnsureThumbBar() {
  if (taskbar_list_) return;  // déjà posé

  // ITaskbarList3 nécessite COM initialisé sur le thread UI.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  if (FAILED(::CoCreateInstance(CLSID_TaskbarList, nullptr, CLSCTX_INPROC_SERVER,
                                IID_ITaskbarList3,
                                reinterpret_cast<void**>(&taskbar_list_)))) {
    taskbar_list_ = nullptr;
    return;
  }
  if (FAILED(taskbar_list_->HrInit())) {
    taskbar_list_->Release();
    taskbar_list_ = nullptr;
    return;
  }

  // Icônes (une seule fois).
  icon_prev_ = CreateThumbIcon(DrawPrev);
  icon_play_ = CreateThumbIcon(DrawPlay);
  icon_pause_ = CreateThumbIcon(DrawPause);
  icon_next_ = CreateThumbIcon(DrawNext);

  HWND hwnd = GetHandle();
  if (!hwnd) return;

  THUMBBUTTON buttons[3] = {};
  buttons[0].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  buttons[0].iId = kThumbButtonPrev;
  buttons[0].hIcon = icon_prev_;
  wcscpy_s(buttons[0].szTip, _countof(buttons[0].szTip), L"Precedent");
  buttons[0].dwFlags = THBF_ENABLED;

  buttons[1].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  buttons[1].iId = kThumbButtonPlayPause;
  buttons[1].hIcon = icon_play_;
  wcscpy_s(buttons[1].szTip, _countof(buttons[1].szTip), L"Lecture");
  buttons[1].dwFlags = THBF_ENABLED;

  buttons[2].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  buttons[2].iId = kThumbButtonNext;
  buttons[2].hIcon = icon_next_;
  wcscpy_s(buttons[2].szTip, _countof(buttons[2].szTip), L"Suivant");
  buttons[2].dwFlags = THBF_ENABLED;

  taskbar_list_->ThumbBarAddButtons(hwnd, 3, buttons);
}

// Pousse l'état play-pause + le titre de la fenêtre (« Titre - Artiste »)
// vers la barre des tâches. Best-effort.
void FlutterWindow::UpdateThumbNowPlaying(const std::string& title,
                                          const std::string& artist,
                                          bool playing) {
  EnsureThumbBar();

  // Titre de la fenêtre = « Titre - Artiste » (comme Spotify).
  std::string window_title = "AnyMusic";
  if (!title.empty()) {
    window_title = artist.empty() ? title : title + " - " + artist;
  }
  HWND hwnd = GetHandle();
  if (hwnd) {
    int wide_len =
        ::MultiByteToWideChar(CP_UTF8, 0, window_title.c_str(), -1, nullptr, 0);
    if (wide_len > 0) {
      std::wstring wide(wide_len, L'\0');
      ::MultiByteToWideChar(CP_UTF8, 0, window_title.c_str(), -1, &wide[0],
                            wide_len);
      ::SetWindowTextW(hwnd, wide.c_str());
    }
  }

  // Bascule l'icône lecture ↔ pause.
  if (taskbar_list_ && hwnd && icon_play_ && icon_pause_) {
    THUMBBUTTON button = {};
    button.dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    button.iId = kThumbButtonPlayPause;
    button.hIcon = playing ? icon_pause_ : icon_play_;
    wcscpy_s(button.szTip, _countof(button.szTip),
             playing ? L"Pause" : L"Lecture");
    button.dwFlags = THBF_ENABLED;
    taskbar_list_->ThumbBarUpdateButtons(hwnd, 1, &button);
  }
}

// Retire le morceau : titre revient à « AnyMusic », icône play.
void FlutterWindow::ClearThumbNowPlaying() {
  HWND hwnd = GetHandle();
  if (hwnd) ::SetWindowTextW(hwnd, L"AnyMusic");

  if (taskbar_list_ && hwnd && icon_play_) {
    THUMBBUTTON button = {};
    button.dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    button.iId = kThumbButtonPlayPause;
    button.hIcon = icon_play_;
    wcscpy_s(button.szTip, _countof(button.szTip), L"Lecture");
    button.dwFlags = THBF_ENABLED;
    taskbar_list_->ThumbBarUpdateButtons(hwnd, 1, &button);
  }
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

    // Bouton agrandir (droite 22 à 66) → HTMAXBUTTON : Windows reconnaît
    // la zone comme bouton maximiser natif — le flyout Snap Layouts
    // apparaît au survol (Win11) et le clic est traité par DefWindowProc
    // (SC_MAXIMIZE / SC_RESTORE) sans aucune intervention Flutter (doc MS :
    // WM_NCHITTEST → HTMAXBUTTON + WS_MAXIMIZEBOX conservé à la création).
    // Sans ce retour, la zone reste HTCLIENT : aucun Snap Layouts, aucun
    // comportement natif (retour 2026-10-26).
    const int max_button_left = rc.right - 66;
    const int max_button_right = rc.right - 22;
    if (pt.y < title_bar_height && pt.x >= max_button_left &&
        pt.x < max_button_right) {
      return HTMAXBUTTON;
    }
  }
  return ::DefSubclassProc(window, message, wparam, lparam);
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Mini-lecteur barre des tâches : un clic sur un bouton ThumbBar arrive
  // en WM_COMMAND avec HIWORD = THBN_CLICKED (0x1800) et LOWORD = identifiant
  // du bouton (doc ITaskbarList3::ThumbBarAddButtons) — HIWORD vaut 0 pour un
  // contrôle enfant classique, JAMAIS pour un clic ThumbBar. On relaie vers
  // Dart via le canal — jamais de logique de lecture ici.
  if (message == WM_COMMAND && HIWORD(wparam) == THBN_CLICKED) {
    const int id = LOWORD(wparam);
    const char* command = nullptr;
    switch (id) {
      case kThumbButtonPrev:
        command = "previous";
        break;
      case kThumbButtonPlayPause:
        command = "playPause";
        break;
      case kThumbButtonNext:
        command = "next";
        break;
    }
    if (command && window_channel_) {
      window_channel_->InvokeMethod(
          "onTaskbarCommand",
          std::make_unique<flutter::EncodableValue>(
              flutter::EncodableValue(command)));
    }
    return 0;
  }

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
