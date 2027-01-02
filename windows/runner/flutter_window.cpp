#include "flutter_window.h"

#include <commctrl.h>
#include <dwmapi.h>
#include <objbase.h>
#include <windowsx.h>

#include <cstdint>
#include <cstring>
#include <functional>
#include <memory>
#include <optional>
#include <string>

#include "audio_reverb.h"
#include "audio_import.h"
#include "flutter/generated_plugin_registrant.h"

namespace {

// Identifiants des boutons du mini-lecteur ThumbBar. WM_COMMAND renvoie
// LOWORD(wparam) = identifiant ; on relaie ensuite à Dart.
constexpr int kThumbButtonPrev = 1;
constexpr int kThumbButtonPlayPause = 2;
constexpr int kThumbButtonNext = 3;
constexpr int kThumbButtonLike = 4;

// --- Géométrie de la zone du bouton agrandir (source unique) ----------
// 44 px centrés sur Right-66 (bande barre de titre de 48 px) — en
// coordonnées CLIENTES. La même défaut sert au hit-test WM_NCHITTEST
// (HTMAXBUTTON -> flyout Snap Layouts + clic) et à la décision du clic
// au relâchement : ne jamais la dupliquer d'un endroit à l'autre.
constexpr int kTitleBarHeight = 48;
constexpr int kMaxButtonLeftInset = 88;   // zone = [right-88, right-44[
constexpr int kMaxButtonRightInset = 44;
constexpr UINT_PTR kMaxButtonHoverTimer = 1;
// Zone des trois boutons (min Right-110, agrandir Right-66, fermer
// Right-22) : la bande droite de 130 px est exclue du HTCAPTION (drag).
constexpr int kButtonsZoneInset = 130;

// Zone du bouton retour des routes de haut niveau (GlassAppBar leading :
// padding horizontal 8 + cible 44 => [8, 52[ en coordonnees clientes).
// La bande gauche de 64 px est exclue du HTCAPTION : sinon Windows avale
// le clic et le retour ne repond JAMAIS (bug 2026-11-18, mesure
// WM_NCHITTEST = HTCAPTION sur tout le bouton). Le reste de la bande
// reste un titre natif — deplacement + Snap 11 inchanges.
constexpr int kBackButtonZoneInset = 64;

// Bordure de redimensionnement native (8 px sur Windows 10/11).
int ResizeFrame() {
  return ::GetSystemMetrics(SM_CXFRAME) + ::GetSystemMetrics(SM_CXPADDEDBORDER);
}

// Bord ou coin de redimensionnement sous [pt] (coordonnées clientes), sinon
// HTNOWHERE. Le contenu va jusqu'aux quatre bords : une bordure réservée à
// Windows se verrait comme une bande noire.
LRESULT ResizeEdge(HWND top_level, POINT pt) {
  if (::IsZoomed(top_level)) return HTNOWHERE;
  RECT rc;
  ::GetClientRect(top_level, &rc);
  const int frame = ResizeFrame();
  const bool left = pt.x < frame;
  const bool right = pt.x >= rc.right - frame;
  if (pt.y < frame) return left ? HTTOPLEFT : right ? HTTOPRIGHT : HTTOP;
  if (pt.y >= rc.bottom - frame) {
    return left ? HTBOTTOMLEFT : right ? HTBOTTOMRIGHT : HTBOTTOM;
  }
  return left ? HTLEFT : right ? HTRIGHT : HTNOWHERE;
}

bool IsInMaxButtonZone(const POINT& pt, const RECT& rc) {
  return pt.y >= 0 && pt.y < kTitleBarHeight &&
         pt.x >= rc.right - kMaxButtonLeftInset &&
         pt.x < rc.right - kMaxButtonRightInset;
}

// Crée une icône 32×32 ARGB : un glyphe dessiné par [draw] (repère 32×32) sur
// fond transparent. GDI n'écrit pas l'alpha et ne lisse pas les bords : le
// dessin se fait 4 fois plus grand, puis chaque pixel de l'icône prend la
// couleur moyenne et l'opacité de ses 16 points colorés.
HICON CreateThumbIcon(const std::function<void(HDC)>& draw) {
  const int size = 32;
  const int scale = 4;
  const int big = size * scale;
  HDC screen_dc = ::GetDC(nullptr);
  HDC mem_dc = ::CreateCompatibleDC(screen_dc);
  const auto create_bitmap = [&](int side, void** bits) {
    BITMAPV5HEADER header = {};
    header.bV5Size = sizeof(header);
    header.bV5Width = side;
    header.bV5Height = -side;  // top-down
    header.bV5Planes = 1;
    header.bV5BitCount = 32;
    header.bV5Compression = BI_RGB;
    return ::CreateDIBSection(screen_dc, reinterpret_cast<BITMAPINFO*>(&header),
                              DIB_RGB_COLORS, bits, nullptr, 0);
  };
  void* big_bits = nullptr;
  void* bits = nullptr;
  HBITMAP canvas = create_bitmap(big, &big_bits);
  HBITMAP color = create_bitmap(size, &bits);
  HICON icon = nullptr;
  if (canvas && big_bits && color && bits) {
    HBITMAP old = static_cast<HBITMAP>(::SelectObject(mem_dc, canvas));
    std::memset(big_bits, 0, big * big * 4);  // fond transparent
    ::SetMapMode(mem_dc, MM_ANISOTROPIC);
    ::SetWindowExtEx(mem_dc, size, size, nullptr);
    ::SetViewportExtEx(mem_dc, big, big, nullptr);
    draw(mem_dc);
    ::GdiFlush();
    const auto* src = static_cast<const uint8_t*>(big_bits);
    auto* dst = static_cast<uint8_t*>(bits);
    for (int y = 0; y < size; ++y) {
      for (int x = 0; x < size; ++x) {
        int sum[3] = {0, 0, 0};
        int covered = 0;
        for (int sy = 0; sy < scale; ++sy) {
          for (int sx = 0; sx < scale; ++sx) {
            const uint8_t* p =
                src + ((y * scale + sy) * big + x * scale + sx) * 4;  // BGRA
            if (!(p[0] | p[1] | p[2])) continue;
            for (int c = 0; c < 3; ++c) sum[c] += p[c];
            ++covered;
          }
        }
        uint8_t* out = dst + (y * size + x) * 4;
        for (int c = 0; c < 3; ++c) {
          out[c] = covered ? static_cast<uint8_t>(sum[c] / covered) : 0;
        }
        out[3] = static_cast<uint8_t>(covered * 255 / (scale * scale));
      }
    }
    // Masque monochrome vide : la transparence est portée par l'alpha.
    HBITMAP mask = ::CreateBitmap(size, size, 1, 1, nullptr);
    ICONINFO info = {};
    info.fIcon = TRUE;
    info.hbmColor = color;
    info.hbmMask = mask;
    icon = ::CreateIconIndirect(&info);
    ::DeleteObject(mask);
    ::SelectObject(mem_dc, old);
  }
  if (canvas) ::DeleteObject(canvas);
  if (color) ::DeleteObject(color);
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

// Cœur plein, réduit de [inset] tout autour.
void FillHeart(HDC dc, COLORREF color, int inset) {
  HBRUSH brush = ::CreateSolidBrush(color);
  HGDIOBJ old_brush = ::SelectObject(dc, brush);
  HGDIOBJ old_pen = ::SelectObject(dc, ::GetStockObject(NULL_PEN));
  const int bottom = 27 - inset - inset / 2;
  POINT heart[] = {{16, 11 + inset},
                   {13, 6 + inset},
                   {4 + inset, 4 + inset},
                   {4 + inset, 13},
                   {4 + inset, 19 - inset / 2},
                   {11, 23 - inset},
                   {16, bottom},
                   {21, 23 - inset},
                   {28 - inset, 19 - inset / 2},
                   {28 - inset, 13},
                   {28 - inset, 4 + inset},
                   {19, 6 + inset},
                   {16, 11 + inset}};
  ::BeginPath(dc);
  ::PolyBezier(dc, heart, 13);
  ::EndPath(dc);
  ::FillPath(dc);
  ::SelectObject(dc, old_pen);
  ::SelectObject(dc, old_brush);
  ::DeleteObject(brush);
}

// Pas encore aimé : contour blanc (le noir redevient transparent).
void DrawHeartOutline(HDC dc) {
  FillHeart(dc, RGB(255, 255, 255), 0);
  FillHeart(dc, RGB(0, 0, 0), 2);
}

// Aimé : cœur plein, or de l'app.
void DrawHeartFilled(HDC dc) { FillHeart(dc, RGB(0xE6, 0xB0, 0x4A), 0); }

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  // Annoncé par l'Explorateur quand le bouton de l'app existe dans la barre
  // des tâches : seul moment fiable pour poser les boutons ThumbBar.
  taskbar_created_message_ = ::RegisterWindowMessageW(L"TaskbarButtonCreated");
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
  ::SetWindowSubclass(child_hwnd_, &FlutterWindow::ChildSubclassProc, 1,
                      reinterpret_cast<DWORD_PTR>(this));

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
        } else if (call.method_name() == "setTaskbarLiked") {
          // null : aucun morceau, le bouton est grisé.
          const auto* liked = std::get_if<bool>(call.arguments());
          UpdateThumbLike(liked != nullptr, liked != nullptr && *liked);
          result->Success();
        } else if (call.method_name() == "clearTaskbarNowPlaying") {
          ClearThumbNowPlaying();
          result->Success();
        } else if (call.method_name() == "setFullscreen") {
          const auto* value = std::get_if<bool>(call.arguments());
          SetFullscreen(value != nullptr && *value);
          result->Success();
        } else if (call.method_name() == "getPlacement") {
          result->Success(GetPlacement());
        } else if (call.method_name() == "pickAudio") {
          result->Success(PickAudioFiles(GetHandle()));
        } else if (call.method_name() == "setPlacement") {
          const auto* saved =
              std::get_if<flutter::EncodableList>(call.arguments());
          if (saved) SetPlacement(*saved);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  // Réverbération de la musique : niveau de 0 à 1, vrai si appliquée.
  audio_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "anymusic/audio",
          &flutter::StandardMethodCodec::GetInstance());
  audio_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        const auto* level = std::get_if<double>(call.arguments());
        if (call.method_name() != "setReverb" || !level) {
          result->NotImplemented();
          return;
        }
        result->Success(flutter::EncodableValue(
            SetAudioReverb(static_cast<float>(*level))));
      });

  // Mini-lecteur flottant : la même fenêtre, réduite à une pastille toujours
  // visible. « minimized » et « activated » partent vers Dart, qui change
  // l'interface puis demande la forme voulue.
  mini_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "anymusic/mini",
          &flutter::StandardMethodCodec::GetInstance());
  mini_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "show") {
          const auto* rect =
              std::get_if<flutter::EncodableList>(call.arguments());
          result->Success(
              flutter::EncodableValue(rect != nullptr && ShowMini(*rect)));
        } else if (call.method_name() == "drag") {
          const auto* start = std::get_if<bool>(call.arguments());
          result->Success(DragMini(start != nullptr && *start));
        } else if (call.method_name() == "hide") {
          if (mini_) ::ShowWindow(GetHandle(), SW_HIDE);
          result->Success();
        } else if (call.method_name() == "close") {
          const auto* minimized = std::get_if<bool>(call.arguments());
          CloseMini(minimized != nullptr && *minimized);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (show_maximized_) {
      ::ShowWindow(GetHandle(), SW_SHOWMAXIMIZED);
    } else {
      this->Show();
    }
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
  if (icon_like_) {
    ::DestroyIcon(icon_like_);
    icon_like_ = nullptr;
  }
  if (icon_liked_) {
    ::DestroyIcon(icon_liked_);
    icon_liked_ = nullptr;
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
  if (!taskbar_list_) {
    // ITaskbarList3 nécessite COM initialisé sur le thread UI.
    ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    if (FAILED(::CoCreateInstance(CLSID_TaskbarList, nullptr,
                                  CLSCTX_INPROC_SERVER, IID_ITaskbarList3,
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
    icon_like_ = CreateThumbIcon(DrawHeartOutline);
    icon_liked_ = CreateThumbIcon(DrawHeartFilled);
  }
  AddThumbButtons();
}

// Pose les quatre boutons (Windows n'en accepte plus après cet appel). Échoue (et sera retenté à « TaskbarButtonCreated »)
// si Windows n'a pas encore créé le bouton de l'app dans la barre des tâches :
// c'est la course qui faisait disparaître le mini-lecteur au démarrage.
bool FlutterWindow::AddThumbButtons() {
  if (thumb_buttons_added_) return true;
  HWND hwnd = GetHandle();
  if (!taskbar_list_ || !hwnd) return false;

  THUMBBUTTON buttons[4] = {};
  buttons[0].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  buttons[0].iId = kThumbButtonPrev;
  buttons[0].hIcon = icon_prev_;
  wcscpy_s(buttons[0].szTip, _countof(buttons[0].szTip), L"Precedent");
  buttons[0].dwFlags = THBF_ENABLED;

  buttons[1].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  buttons[1].iId = kThumbButtonPlayPause;
  buttons[1].hIcon = thumb_playing_ ? icon_pause_ : icon_play_;
  wcscpy_s(buttons[1].szTip, _countof(buttons[1].szTip),
           thumb_playing_ ? L"Pause" : L"Lecture");
  buttons[1].dwFlags = THBF_ENABLED;

  buttons[2].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  buttons[2].iId = kThumbButtonNext;
  buttons[2].hIcon = icon_next_;
  wcscpy_s(buttons[2].szTip, _countof(buttons[2].szTip), L"Suivant");
  buttons[2].dwFlags = THBF_ENABLED;

  buttons[3] = LikeButton();

  thumb_buttons_added_ =
      SUCCEEDED(taskbar_list_->ThumbBarAddButtons(hwnd, 4, buttons));
  return thumb_buttons_added_;
}

// Bouton J'aime : cœur vide ou plein, grisé tant que rien n'est lu.
THUMBBUTTON FlutterWindow::LikeButton() const {
  THUMBBUTTON button = {};
  button.dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  button.iId = kThumbButtonLike;
  button.hIcon = thumb_liked_ ? icon_liked_ : icon_like_;
  wcscpy_s(button.szTip, _countof(button.szTip),
           thumb_liked_ ? L"Retirer des titres lik\u00E9s"
                        : L"Ajouter aux titres lik\u00E9s");
  button.dwFlags = thumb_has_track_ ? THBF_ENABLED : THBF_DISABLED;
  return button;
}

void FlutterWindow::UpdateThumbLike(bool has_track, bool liked) {
  thumb_has_track_ = has_track;
  thumb_liked_ = liked;
  EnsureThumbBar();
  HWND hwnd = GetHandle();
  if (!thumb_buttons_added_ || !hwnd) return;  // posé plus tard, bon état
  THUMBBUTTON button = LikeButton();
  taskbar_list_->ThumbBarUpdateButtons(hwnd, 1, &button);
}

void FlutterWindow::UpdateThumbPlayPause(bool playing) {
  thumb_playing_ = playing;
  HWND hwnd = GetHandle();
  if (!taskbar_list_ || !hwnd || !icon_play_ || !icon_pause_) return;
  if (!AddThumbButtons()) return;  // posés plus tard avec le bon état
  THUMBBUTTON button = {};
  button.dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  button.iId = kThumbButtonPlayPause;
  button.hIcon = playing ? icon_pause_ : icon_play_;
  wcscpy_s(button.szTip, _countof(button.szTip),
           playing ? L"Pause" : L"Lecture");
  button.dwFlags = THBF_ENABLED;
  taskbar_list_->ThumbBarUpdateButtons(hwnd, 1, &button);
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

  UpdateThumbPlayPause(playing);
}

// Retire le morceau : titre revient à « AnyMusic », icône play.
void FlutterWindow::ClearThumbNowPlaying() {
  HWND hwnd = GetHandle();
  if (hwnd) ::SetWindowTextW(hwnd, L"AnyMusic");
  UpdateThumbPlayPause(false);
}

// Entre en plein écran sur l'écran qui porte la fenêtre, ou rend le style et
// le placement d'origine (méthode documentée par Microsoft : style sans
// cadre, puis fenêtre aux dimensions exactes du moniteur).
void FlutterWindow::SetFullscreen(bool fullscreen) {
  HWND hwnd = GetHandle();
  if (!hwnd || fullscreen == fullscreen_) return;
  if (fullscreen) {
    MONITORINFO info = {};
    info.cbSize = sizeof(info);
    placement_before_fullscreen_.length = sizeof(WINDOWPLACEMENT);
    if (!::GetWindowPlacement(hwnd, &placement_before_fullscreen_) ||
        !::GetMonitorInfo(::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST),
                          &info)) {
      return;
    }
    style_before_fullscreen_ = ::GetWindowLongPtr(hwnd, GWL_STYLE);
    fullscreen_ = true;
    ::SetWindowLongPtr(
        hwnd, GWL_STYLE,
        style_before_fullscreen_ &
            ~(WS_CAPTION | WS_THICKFRAME | WS_MAXIMIZE));
    const RECT& area = info.rcMonitor;
    ::SetWindowPos(hwnd, HWND_TOP, area.left, area.top, area.right - area.left,
                   area.bottom - area.top,
                   SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    fullscreen_ = false;
    ::SetWindowLongPtr(hwnd, GWL_STYLE,
                       style_before_fullscreen_ & ~WS_MAXIMIZE);
    ::SetWindowPlacement(hwnd, &placement_before_fullscreen_);
    ::SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                       SWP_FRAMECHANGED);
  }
}

// Passe la fenêtre réduite en mini-lecteur, ou change sa taille si elle l'est
// déjà. [rect] : gauche, haut, largeur, hauteur, en pixels de l'écran.
bool FlutterWindow::ShowMini(const flutter::EncodableList& rect) {
  HWND hwnd = GetHandle();
  if (!hwnd || rect.size() != 4) return false;
  LONG values[4];
  for (int i = 0; i < 4; ++i) {
    const auto* value = std::get_if<int32_t>(&rect[i]);
    if (!value) return false;
    values[i] = *value;
  }
  if (!mini_) {
    // Rouverte entre-temps : l'utilisateur veut la grande fenêtre.
    if (!::IsIconic(hwnd) ||
        !::GetWindowPlacement(hwnd, &placement_before_mini_)) {
      return false;
    }
    style_before_mini_ = ::GetWindowLongPtr(hwnd, GWL_STYLE);
    ex_style_before_mini_ = ::GetWindowLongPtr(hwnd, GWL_EXSTYLE);
    mini_ = true;
    ::SetWindowLongPtr(hwnd, GWL_STYLE,
                       style_before_mini_ &
                           ~(WS_CAPTION | WS_THICKFRAME | WS_MAXIMIZEBOX));
    // Un clic sur la pastille ne prend pas le clavier à l'app utilisée ; le
    // bouton de la barre des tâches reste.
    ::SetWindowLongPtr(
        hwnd, GWL_EXSTYLE,
        ex_style_before_mini_ | WS_EX_NOACTIVATE | WS_EX_APPWINDOW);
    SetRoundCorners(true);
    WINDOWPLACEMENT placement = {sizeof(WINDOWPLACEMENT)};
    placement.showCmd = SW_SHOWNOACTIVATE;
    placement.rcNormalPosition = {values[0], values[1], values[0] + values[2],
                                  values[1] + values[3]};
    ::SetWindowPlacement(hwnd, &placement);
  }
  mini_origin_ = {values[0], values[1]};
  PlaceMini(values[2], values[3]);
  return true;
}

// Pose la pastille à son point d'ancrage, ramenée dans l'écran.
void FlutterWindow::PlaceMini(LONG width, LONG height) {
  LONG x = mini_origin_.x;
  LONG y = mini_origin_.y;
  const RECT wanted = {x, y, x + width, y + height};
  MONITORINFO info = {};
  info.cbSize = sizeof(info);
  if (::GetMonitorInfo(::MonitorFromRect(&wanted, MONITOR_DEFAULTTONEAREST),
                       &info)) {
    const RECT& area = info.rcWork;
    if (x + width > area.right) x = area.right - width;
    if (y + height > area.bottom) y = area.bottom - height;
    if (x < area.left) x = area.left;
    if (y < area.top) y = area.top;
  }
  ::SetWindowPos(GetHandle(), HWND_TOPMOST, x, y, width, height,
                 SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
}

// Déplacement à la souris, sans la boucle modale de Windows : elle activerait
// la fenêtre. Renvoie le coin haut gauche.
flutter::EncodableValue FlutterWindow::DragMini(bool start) {
  POINT cursor;
  RECT rect;
  if (!mini_ || !::GetCursorPos(&cursor) ||
      !::GetWindowRect(GetHandle(), &rect)) {
    return flutter::EncodableValue();
  }
  if (start) {
    mini_grab_ = {cursor.x - rect.left, cursor.y - rect.top};
  } else {
    mini_origin_ = {cursor.x - mini_grab_.x, cursor.y - mini_grab_.y};
    PlaceMini(rect.right - rect.left, rect.bottom - rect.top);
    ::GetWindowRect(GetHandle(), &rect);
    mini_origin_ = {rect.left, rect.top};
  }
  return flutter::EncodableValue(flutter::EncodableList{
      flutter::EncodableValue(static_cast<int32_t>(rect.left)),
      flutter::EncodableValue(static_cast<int32_t>(rect.top))});
}

// Rend la grande fenêtre telle qu'elle était, ouverte ou réduite.
void FlutterWindow::CloseMini(bool minimized) {
  HWND hwnd = GetHandle();
  if (!hwnd || !mini_) return;
  ::ShowWindow(hwnd, SW_HIDE);
  ::SetWindowLongPtr(hwnd, GWL_STYLE,
                     style_before_mini_ &
                         ~(WS_MINIMIZE | WS_MAXIMIZE | WS_VISIBLE));
  ::SetWindowLongPtr(hwnd, GWL_EXSTYLE, ex_style_before_mini_);
  SetRoundCorners(false);
  ::SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED);
  WINDOWPLACEMENT placement = placement_before_mini_;
  const bool maximized = (placement.flags & WPF_RESTORETOMAXIMIZED) != 0;
  placement.showCmd = minimized   ? SW_SHOWMINNOACTIVE
                      : maximized ? SW_SHOWMAXIMIZED
                                  : SW_SHOWNORMAL;
  // Encore en mode mini : cette réduction-là ne doit pas le rouvrir.
  ::SetWindowPlacement(hwnd, &placement);
  mini_ = false;
  if (!minimized) {
    ::SetForegroundWindow(hwnd);
    // Déjà active (barre des tâches) : Windows ne rend pas le clavier seul.
    ::SetFocus(::GetWindow(hwnd, GW_CHILD));
  }
}

void FlutterWindow::SetRoundCorners(bool round) {
  // DWMWA_WINDOW_CORNER_PREFERENCE : 2 = arrondis, 0 = choix de Windows.
  // Sans effet sous Windows 10.
  const DWORD preference = round ? 2 : 0;
  ::DwmSetWindowAttribute(GetHandle(), 33, &preference, sizeof(preference));
}

void FlutterWindow::NotifyMini(const char* event) {
  if (mini_channel_) mini_channel_->InvokeMethod(event, nullptr);
}

flutter::EncodableValue FlutterWindow::GetPlacement() {
  HWND hwnd = GetHandle();
  WINDOWPLACEMENT placement = {sizeof(WINDOWPLACEMENT)};
  if (fullscreen_) {
    placement = placement_before_fullscreen_;
  } else if (mini_) {
    placement = placement_before_mini_;
  } else if (!::GetWindowPlacement(hwnd, &placement)) {
    return flutter::EncodableValue();
  }
  const bool maximized =
      placement.showCmd == SW_SHOWMAXIMIZED ||
      (placement.showCmd == SW_SHOWMINIMIZED &&
       (placement.flags & WPF_RESTORETOMAXIMIZED) != 0);
  RECT rect = placement.rcNormalPosition;
  if (!fullscreen_ && placement.showCmd == SW_SHOWNORMAL) {
    // Ancrée sur un côté de l'écran, la fenêtre n'a plus sa taille normale.
    ::GetWindowRect(hwnd, &rect);
  }
  return flutter::EncodableValue(flutter::EncodableList{
      flutter::EncodableValue(maximized),
      flutter::EncodableValue(static_cast<int32_t>(rect.left)),
      flutter::EncodableValue(static_cast<int32_t>(rect.top)),
      flutter::EncodableValue(static_cast<int32_t>(rect.right)),
      flutter::EncodableValue(static_cast<int32_t>(rect.bottom))});
}

void FlutterWindow::SetPlacement(const flutter::EncodableList& saved) {
  if (saved.size() != 5) return;
  const auto* maximized = std::get_if<bool>(&saved[0]);
  LONG edges[4];
  for (int i = 0; i < 4; ++i) {
    const auto* edge = std::get_if<int32_t>(&saved[i + 1]);
    if (!edge) return;
    edges[i] = *edge;
  }
  const RECT rect = {edges[0], edges[1], edges[2], edges[3]};
  // Écran débranché depuis : la fenêtre serait hors de vue.
  if (!maximized || ::IsRectEmpty(&rect) ||
      !::MonitorFromRect(&rect, MONITOR_DEFAULTTONULL)) {
    return;
  }
  // Deux fois : passer sur un écran d'une autre échelle redimensionne la
  // fenêtre, le second appel rend la taille voulue.
  for (int i = 0; i < 2; ++i) {
    ::SetWindowPos(GetHandle(), nullptr, rect.left, rect.top,
                   rect.right - rect.left, rect.bottom - rect.top,
                   SWP_NOZORDER | SWP_NOACTIVATE);
  }
  show_maximized_ = *maximized;
}

// Sous-classe minimale de la fenetre enfant Flutter : intercepte UNIQUEMENT
// WM_NCHITTEST pour declarer "pas moi" (HTTRANSPARENT) sur les zones qui
// appartiennent a la fenetre PARENTE — le hit-test retombe alors sur le
// parent, seul endroit ou Windows gere nativement deplacement/snap/boutons.
//
// Bug 2026-10-26 (preuve par sondage) : renvoyer HTCAPTION depuis l'enfant
// faisait demarrer la boucle SC_MOVE DE L'ENFANT — le contenu glissait dans
// le cadre sans que la fenetre ne bouge (jamais sorti du cadre, traînees de
// fantomes, aucun Snap 11, aucun Snap Layouts).
//
// NE touche PAS a WM_NCCALCSIZE ni WM_ERASEBKGND : causerait des bandes
// sombres (bug T14/T15). Tous les autres messages passent a
// DefSubclassProc -> traitement Flutter natif (boutons min/fermer, contenu).
LRESULT CALLBACK FlutterWindow::ChildSubclassProc(HWND window, UINT message,
                                                    WPARAM wparam,
                                                    LPARAM lparam,
                                                    UINT_PTR subclass_id,
                                                    DWORD_PTR ref_data) {
  const auto* self = reinterpret_cast<const FlutterWindow*>(ref_data);
  // Souris sur le bouton agrandir (zone du parent) : Windows signale aussitôt
  // une sortie à l'enfant, qui éteindrait le survol relayé.
  if (message == WM_MOUSELEAVE && self && self->max_button_hovered_) {
    return 0;
  }
  // Mini-lecteur : au clic, Flutter prend le clavier, ce qui activerait la
  // fenêtre et la rouvrirait. Refusé le temps de l'appui.
  if (self && self->mini_) {
    if (message == WM_MOUSEACTIVATE) return MA_NOACTIVATE;
    if (message == WM_LBUTTONDOWN || message == WM_RBUTTONDOWN ||
        message == WM_MBUTTONDOWN) {
      HHOOK hook = ::SetWindowsHookEx(
          WH_CBT,
          [](int code, WPARAM w, LPARAM l) -> LRESULT {
            return code == HCBT_ACTIVATE || code == HCBT_SETFOCUS
                       ? 1
                       : ::CallNextHookEx(nullptr, code, w, l);
          },
          nullptr, ::GetCurrentThreadId());
      const LRESULT result =
          ::DefSubclassProc(window, message, wparam, lparam);
      if (hook) ::UnhookWindowsHookEx(hook);
      return result;
    }
  }
  // Plein écran ou mini-lecteur : ni titre ni bouton natif, tout revient à
  // Flutter.
  if (message == WM_NCHITTEST && !(self && self->bare())) {
    POINT pt = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
    ::ScreenToClient(window, &pt);
    RECT rc;
    ::GetClientRect(window, &rc);

    if (ResizeEdge(::GetAncestor(window, GA_ROOT), pt) != HTNOWHERE) {
      return HTTRANSPARENT;
    }

    // Zone barre de titre : haut 48px, sauf la zone des boutons
    // (droite 130px : minimiser Right-110, agrandir Right-66,
    // fermer Right-22) et la zone du bouton retour (gauche 64px,
    // GlassAppBar des routes de haut niveau). Le parent decide du
    // HTCAPTION (drag + snap) ; une zone carvee ne se declare pas
    // HTTRANSPARENT : DefSubclassProc repond HTCLIENT et le clic part
    // vers Flutter (bouton retour, pastille de controles).
    if (pt.y < kTitleBarHeight && pt.x >= kBackButtonZoneInset &&
        pt.x < rc.right - kButtonsZoneInset) {
      return HTTRANSPARENT;
    }

    // Bouton agrandir : 44px centres sur Right-66 => [Right-88, Right-44[.
    // HTTRANSPARENT -> le parent repond HTMAXBUTTON : flyout Snap Layouts
    // au survol (Win11) + clic traite nativement (SC_MAXIMIZE/SC_RESTORE).
    if (IsInMaxButtonZone(pt, rc)) {
      return HTTRANSPARENT;
    }
  }
  return ::DefSubclassProc(window, message, wparam, lparam);
}

void FlutterWindow::EndMaxButtonHover() {
  if (!max_button_hovered_) return;
  max_button_hovered_ = false;
  ::KillTimer(GetHandle(), kMaxButtonHoverTimer);
  ::SendMessage(child_hwnd_, WM_MOUSELEAVE, 0, 0);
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
  // Windows vient de (re)créer le bouton de l'app dans la barre des tâches
  // (premier affichage, ou Explorateur redémarré) : les boutons ThumbBar
  // doivent être (re)posés maintenant — avant, l'appel échoue en silence.
  if (taskbar_created_message_ != 0 && message == taskbar_created_message_) {
    thumb_buttons_added_ = false;
    EnsureThumbBar();
    return 0;
  }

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
      case kThumbButtonLike:
        command = "toggleLike";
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

  // Hit-test natif au niveau de la fenetre PARENTE — l'enfant renvoie
  // HTTRANSPARENT sur la barre, donc c'est ICI que Windows decide (bug
  // 2026-10-26 : depuis l'enfant, la boucle SC_MOVE demarrait sur
  // l'enfant lui-meme et la fenetre ne bougeait plus).
  // - barre de titre (hors boutons) -> HTCAPTION : deplacement + Snap 11
  //   geres nativement par Windows sur la vraie fenetre top-level ;
  // - bouton agrandir (44px centres sur Right-66) -> HTMAXBUTTON : flyout
  //   Snap Layouts au survol (Win11, doc MS : HTMAXBUTTON + WS_MAXIMIZEBOX)
  //   + clic transforme en WM_SYSCOMMAND plus bas (SC_MAXIMIZE / SC_RESTORE) ;
  // - bords et coins (8px) -> ResizeEdge : redimensionnement natif ;
  // - ailleurs : on laisse la chaine habituelle (HandleTopLevelWindowProc
  //   puis DefWindowProc) — HTCLIENT pour le contenu Flutter.
  if (message == WM_NCHITTEST && !bare()) {
    POINT pt = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
    ::ScreenToClient(hwnd, &pt);
    RECT rc;
    ::GetClientRect(hwnd, &rc);
    const LRESULT edge = ResizeEdge(hwnd, pt);
    if (edge != HTNOWHERE) return edge;
    // Meme carve que l'enfant (ChildSubclassProc) : la bande du bouton
    // retour (gauche 64px) n'est jamais un titre — le clic va a Flutter.
    if (pt.y < kTitleBarHeight && pt.x >= kBackButtonZoneInset &&
        pt.x < rc.right - kButtonsZoneInset) {
      return HTCAPTION;
    }
    if (IsInMaxButtonZone(pt, rc)) {
      return HTMAXBUTTON;
    }
  }

  // --- Survol du bouton agrandir, relayé à Flutter ----------------------
  if (message == WM_NCMOUSEMOVE) {
    if (wparam == HTMAXBUTTON) {
      TRACKMOUSEEVENT track = {sizeof(track), TME_LEAVE | TME_NONCLIENT, hwnd,
                               0};
      ::TrackMouseEvent(&track);
      max_button_hovered_ = true;
      POINT pt = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      ::ScreenToClient(child_hwnd_, &pt);
      ::SendMessage(child_hwnd_, WM_MOUSEMOVE, 0, MAKELPARAM(pt.x, pt.y));
    } else {
      EndMaxButtonHover();
    }
  } else if (max_button_hovered_ &&
             (message == WM_NCMOUSELEAVE ||
              (message == WM_TIMER && wparam == kMaxButtonHoverTimer))) {
    // Le menu d'ancrage prend la souris sans qu'elle quitte le bouton : le
    // survol dure jusqu'à ce que le curseur en sorte vraiment.
    POINT pt;
    RECT rc;
    ::GetClientRect(hwnd, &rc);
    if (::GetCursorPos(&pt) && ::ScreenToClient(hwnd, &pt) &&
        IsInMaxButtonZone(pt, rc)) {
      ::SetTimer(hwnd, kMaxButtonHoverTimer, 50, nullptr);
    } else {
      EndMaxButtonHover();
    }
  }

  // Windows place le menu d'ancrage sous le bouton agrandir qu'on lui décrit.
  // Sa réponse par défaut (barre native, moins haute) mettait le menu sur la
  // moitié basse du nôtre, où il avalait le clic.
  if (message == WM_GETTITLEBARINFOEX && !bare()) {
    const LRESULT result = ::DefWindowProc(hwnd, message, wparam, lparam);
    RECT rc;
    ::GetClientRect(hwnd, &rc);
    RECT button = {rc.right - kMaxButtonLeftInset, 0,
                   rc.right - kMaxButtonRightInset, kTitleBarHeight};
    ::MapWindowPoints(hwnd, nullptr, reinterpret_cast<POINT*>(&button), 2);
    // Indice 3 : bouton agrandir (doc TITLEBARINFOEX).
    reinterpret_cast<TITLEBARINFOEX*>(lparam)->rgrect[3] = button;
    return result;
  }

  // --- Clic natif sur le bouton agrandir -------------------------------
  // La zone répond HTMAXBUTTON (voir ci-dessus) mais Windows ne dessine
  // aucun bouton (pas de WS_SYSMENU) : DefWindowProc ne transforme PAS
  // le clic en commande système (mesure 2026-10-27 : appui +
  // relâchement = aucun effet). On le fait ici, comme les applications
  // à barre de titre custom (Notepad, Edge) : relâchement dans le
  // bouton -> WM_SYSCOMMAND SC_MAXIMIZE / SC_RESTORE natif. La capture
  // souris (comme le bouton natif) garantit le relâchement même hors
  // fenêtre ; relâchement ailleurs = clic annulé, aucun effet.
  if (message == WM_NCLBUTTONDOWN || message == WM_NCLBUTTONDBLCLK) {
    max_button_pressed_ = (wparam == HTMAXBUTTON);
    if (max_button_pressed_) {
      ::SetCapture(hwnd);
      return 0;
    }
  } else if (message == WM_NCLBUTTONUP ||
             (message == WM_LBUTTONUP &&
              (::GetCapture() == hwnd || max_button_pressed_))) {
    // Décision du clic au relâchement. Pendant la capture, Windows
    // contourne le hit-test non-client : le relâchement arrive en
    // WM_LBUTTONUP (client), JAMAIS en WM_NCLBUTTONUP — mesure
    // 2026-10-27 (journal : WM_NCLBUTTONDOWN HTMAXBUTTON puis
    // WM_LBUTTONUP client). On teste donc le point de relâchement
    // contre la zone du bouton (IsInMaxButtonZone) : encore dessus ->
    // WM_SYSCOMMAND SC_MAXIMIZE / SC_RESTORE natif ; ailleurs -> clic
    // annulé, sans jamais rien faire passer à l'enfant (qui n'a pas vu
    // l'appui, il ne doit pas voir le relâchement non plus).
    // Capture à nous sans appui dans le bouton : absorption du simple
    // relâchement orphelin (l'enfant n'a vu ni appui ni relâchement).
    //
    // ATTENTION : ReleaseCapture() envoie WM_CAPTURECHANGED de façon
    // SYNCHRONE, dont le traitement plus bas remet max_button_pressed_
    // à false — l'état doit être lu AVANT (mesure 2026-10-27 : le clic
    // partait jamais tant qu'on testait après ReleaseCapture).
    const bool pressed = max_button_pressed_;
    if (::GetCapture() == hwnd) {
      ::ReleaseCapture();
    }
    max_button_pressed_ = false;
    if (pressed) {
      POINT pt = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      if (message == WM_NCLBUTTONUP) {
        ::ScreenToClient(hwnd, &pt);  // message non-client : écran
      }
      RECT rc;
      ::GetClientRect(hwnd, &rc);
      if (IsInMaxButtonZone(pt, rc)) {
        ::PostMessage(hwnd, WM_SYSCOMMAND,
                      ::IsZoomed(hwnd) ? SC_RESTORE : SC_MAXIMIZE, 0);
      }
      return 0;
    }
    return 0;
  } else if (message == WM_CAPTURECHANGED) {
    // Capture perdue (autre fenêtre, système) : le clic est annulé.
    max_button_pressed_ = false;
  }

  // Mini-lecteur : barre des tâches ou Alt+Tab, l'utilisateur veut l'app.
  if (mini_ &&
      ((message == WM_ACTIVATE && LOWORD(wparam) != WA_INACTIVE) ||
       (message == WM_SYSCOMMAND && ((wparam & 0xFFF0) == SC_MINIMIZE ||
                                     (wparam & 0xFFF0) == SC_RESTORE)))) {
    NotifyMini("activated");
    return 0;
  }

  // --- Maximisation bornée à la zone de travail ------------------------
  // La fenêtre maximisée s'arrête au-dessus de la barre des tâches, qui
  // reste visible. Sans ce traitement, DefWindowProc maximise une
  // fenêtre SANS WS_CAPTION sur tout le moniteur (mesure 2026-10-27 :
  // (-7,-7)-(1927,1087) sur 1920x1080 = recouvre la barre des tâches
  // (0,1032)-(1920,1080), qui passe sous la fenêtre et disparaît).
  // Mesure : les valeurs sont utilisées TELLES QUELLES (aucun
  // débordement ajouté par Windows — rect = exactement ptMaxPosition +
  // ptMaxSize). On ajoute donc nous-mêmes le cadre invisible, à
  // l'identique de ce que WM_NCCALCSIZE retire (8 px de chaque côté) :
  // le client remplit la zone de travail bord à bord, et le anneau
  // débordant (invisible, hors cadre étendu DWM) laisse la barre des
  // tâches visible — comme sur une fenêtre native. Position RELATIVE au
  // moniteur (sémantique de DefWindowProc — indispensable sur un écran
  // secondaire ; identique au primaire dont l'origine vaut 0).
  // ptMaxTrackSize garde la valeur par défaut : le
  // redimensionnement manuel reste inchangé.
  if (message == WM_GETMINMAXINFO) {
    auto* mmi = reinterpret_cast<MINMAXINFO*>(lparam);
    HMONITOR monitor = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    MONITORINFO info = {};
    info.cbSize = sizeof(info);
    if (monitor && ::GetMonitorInfo(monitor, &info)) {
      const int frame =
          ::GetSystemMetrics(SM_CXFRAME) + ::GetSystemMetrics(SM_CXPADDEDBORDER);
      mmi->ptMaxPosition.x = info.rcWork.left - info.rcMonitor.left - frame;
      mmi->ptMaxPosition.y = info.rcWork.top - info.rcMonitor.top - frame;
      mmi->ptMaxSize.x = (info.rcWork.right - info.rcWork.left) + 2 * frame;
      mmi->ptMaxSize.y = (info.rcWork.bottom - info.rcWork.top) + 2 * frame;
    }
    return 0;
  }

  // Réduite : Flutter ne se met en veille que si sa vue a une taille nulle,
  // et window_manager avale ce message plus bas. Sans cela l'app dessinait
  // sans fin, fenêtre réduite. La taille revient au WM_SIZE suivant.
  if (message == WM_SIZE && wparam == SIZE_MINIMIZED && child_hwnd_) {
    ::MoveWindow(child_hwnd_, 0, 0, 0, 0, FALSE);
    // Rend à Windows la mémoire qui ne sert pas en arrière-plan ; elle
    // revient à la demande.
    ::SetProcessWorkingSetSize(::GetCurrentProcess(), static_cast<SIZE_T>(-1),
                               static_cast<SIZE_T>(-1));
    if (!mini_) NotifyMini("minimized");
  }

  // Aucune zone non-cliente : le contenu occupe toute la fenêtre, le
  // redimensionnement passe par ResizeEdge. Agrandie, la fenêtre déborde de
  // l'écran de [frame] de chaque côté : à retirer.
  if (message == WM_NCCALCSIZE) {
    if (wparam == TRUE && !fullscreen_ && ::IsZoomed(hwnd)) {
      const int frame = ResizeFrame();
      ::InflateRect(&reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam)->rgrc[0],
                    -frame, -frame);
    }
    return 0;
  }

  // Flutter peint chaque pixel : ne jamais laisser Windows effacer le
  // fond (évite le flash blanc et les artefacts sur les bords).
  if (message == WM_ERASEBKGND) {
    return 1;
  }

  // Peint la bordure non-cliente (fenêtre agrandie seulement) en
  // sombre. Sans cela, Windows peint en blanc par défaut → bordure
  // blanche + artefacts après redimensionnement (retour 2026-10-26).
  if (message == WM_NCPAINT && (fullscreen_ || !::IsZoomed(hwnd))) {
    return 0;
  }
  if (message == WM_NCPAINT) {
    HDC hdc = ::GetWindowDC(hwnd);
    if (hdc) {
      RECT wr;
      ::GetWindowRect(hwnd, &wr);
      const int frame = ResizeFrame();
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
