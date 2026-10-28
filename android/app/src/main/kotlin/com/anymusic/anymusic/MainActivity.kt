package com.anymusic.anymusic

import com.ryanheise.audioservice.AudioServiceActivity

// La super-classe AudioServiceActivity (package audio_service) est requise
// pour lier le service foreground mediaPlayback au moteur Flutter (spec D6).
class MainActivity : AudioServiceActivity()
