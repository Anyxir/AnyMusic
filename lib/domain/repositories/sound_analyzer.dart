/// Contrat de mesure de l'intensité d'un morceau.
library;

import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/models/sound_levels.dart';

/// Une mesure en cours : [levels] se remplit, [stop] l'abandonne.
typedef SoundAnalysis = ({SoundLevels levels, void Function() stop});

abstract interface class SoundAnalyzer {
  /// Mesure [song] en arrière-plan. Un échec laisse les niveaux vides.
  SoundAnalysis start(Song song);
}
