#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <shobjidl.h>

#include <memory>
#include <string>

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

  // Sous-classe de la fenêtre enfant Flutter : intercepte UNIQUEMENT
  // WM_NCHITTEST pour renvoyer HTTRANSPARENT (« pas moi ») sur la barre
  // de titre et le bouton agrandir — le hit-test retombe sur la fenêtre
  // mère, seule à gérer nativement drag / snap / boutons (retour
  // 2026-10-26). NE touche PAS à WM_NCCALCSIZE ni WM_ERASEBKGND
  // (causait des bandes sombres).
  HWND child_hwnd_ = nullptr;

  // Vrai tant qu'un appui a débuté dans le bouton agrandir (zone
  // HTMAXBUTTON) : le relâchement dans le bouton déclenche
  // WM_SYSCOMMAND SC_MAXIMIZE / SC_RESTORE natif (clic annulé sinon,
  // comme le bouton natif). Remis à false à chaque capture perdue.
  bool max_button_pressed_ = false;

  // Souris sur le bouton agrandir. La zone est non-cliente : Flutter n'en
  // reçoit aucun mouvement, on les lui relaie pour que le survol s'anime.
  bool max_button_hovered_ = false;
  void EndMaxButtonHover();

  // Plein écran : la fenêtre couvre l'écran entier, sans bordure de
  // redimensionnement ni zone de titre. Style et placement d'origine sont
  // rendus à la sortie (fenêtre agrandie comprise).
  bool fullscreen_ = false;
  LONG_PTR style_before_fullscreen_ = 0;
  WINDOWPLACEMENT placement_before_fullscreen_ = {sizeof(WINDOWPLACEMENT)};
  void SetFullscreen(bool fullscreen);

  // Position, taille et état agrandi : [agrandie, gauche, haut, droite, bas]
  // en pixels de l'écran. Rendus au démarrage, fenêtre encore cachée ;
  // l'agrandissement attend donc le premier affichage.
  bool show_maximized_ = false;
  flutter::EncodableValue GetPlacement();
  void SetPlacement(const flutter::EncodableList& saved);

  // Mini-lecteur flottant : même fenêtre, sans bordure, toujours au premier
  // plan. Placement et styles d'avant sont rendus à la sortie.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      mini_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      audio_channel_;
  bool mini_ = false;
  LONG_PTR style_before_mini_ = 0;
  LONG_PTR ex_style_before_mini_ = 0;
  WINDOWPLACEMENT placement_before_mini_ = {sizeof(WINDOWPLACEMENT)};
  POINT mini_origin_ = {0, 0};
  POINT mini_grab_ = {0, 0};
  bool ShowMini(const flutter::EncodableList& rect);
  void PlaceMini(LONG width, LONG height);
  flutter::EncodableValue DragMini(bool start);
  void CloseMini(bool minimized);
  void SetRoundCorners(bool round);
  void NotifyMini(const char* event);

  // Ni barre de titre ni bord de redimensionnement.
  bool bare() const { return fullscreen_ || mini_; }

  static LRESULT CALLBACK ChildSubclassProc(HWND window, UINT message,
                                             WPARAM wparam, LPARAM lparam,
                                             UINT_PTR subclass_id,
                                             DWORD_PTR ref_data);

  // Mini-lecteur de la barre des tâches (retour 2026-10-26) : les
  // boutons ThumbBar (précédent / play-pause / suivant) posés via
  // ITaskbarList3, plus le titre de la fenêtre = « Titre - Artiste ».
  // Pointeur COM relâché dans OnDestroy ; icônes détruites aussi là.
  ITaskbarList3* taskbar_list_ = nullptr;
  HICON icon_prev_ = nullptr;
  HICON icon_play_ = nullptr;
  HICON icon_pause_ = nullptr;
  HICON icon_next_ = nullptr;
  HICON icon_like_ = nullptr;
  HICON icon_liked_ = nullptr;

  // Boutons réellement acceptés par la barre des tâches. Faux tant que
  // Windows n'a pas créé le bouton de l'app (course au démarrage) ou après
  // un redémarrage de l'Explorateur : on retente à « TaskbarButtonCreated ».
  bool thumb_buttons_added_ = false;
  // Dernier état lecture connu, réappliqué quand les boutons sont recréés.
  bool thumb_playing_ = false;
  // Dernier état du bouton J'aime : morceau en cours, déjà aimé.
  bool thumb_has_track_ = false;
  bool thumb_liked_ = false;
  // Message enregistré « TaskbarButtonCreated » (0 si indisponible).
  UINT taskbar_created_message_ = 0;

  // Ajoute les quatre boutons si ce n'est pas déjà fait ; vrai si posés.
  bool AddThumbButtons();
  // Bascule l'icône lecture ↔ pause du bouton central.
  void UpdateThumbPlayPause(bool playing);
  // Bouton J'aime dans son état courant.
  THUMBBUTTON LikeButton() const;
  // Bascule le cœur vide ↔ plein ; grisé sans morceau.
  void UpdateThumbLike(bool has_track, bool liked);

  // Pose les boutons ThumbBar (idempotent) : échoue en silence si la
  // plateforme refuse (ITaskbarList3 absent, hôte sans barre des tâches).
  void EnsureThumbBar();

  // Pousse l'état play-pause + le titre de la fenêtre vers la barre des
  // tâches (best-effort, jamais une condition de lecture).
  void UpdateThumbNowPlaying(const std::string& title,
                             const std::string& artist, bool playing);

  // Retire le morceau : titre revient à « AnyMusic », icône play.
  void ClearThumbNowPlaying();
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
