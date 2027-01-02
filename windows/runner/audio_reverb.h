#ifndef RUNNER_AUDIO_REVERB_H_
#define RUNNER_AUDIO_REVERB_H_

#include "../../native/reverb.h"

// Dose la réverbération de la musique. Le premier appel s'insère dans la
// sortie son de Windows (WASAPI) de cette app seulement : la sortie doit
// ensuite être rouverte. Renvoie faux si la sortie son est introuvable.
bool SetAudioReverb(float level);

#endif  // RUNNER_AUDIO_REVERB_H_
