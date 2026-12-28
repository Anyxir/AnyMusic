package com.anymusic.anymusic

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

// La super-classe AudioServiceActivity (package audio_service) est requise
// pour lier le service foreground mediaPlayback au moteur Flutter (spec D6).
class MainActivity : AudioServiceActivity() {
    private var pickResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Le moteur survit à l'activité : les téléchargements ne passent que
        // par le contexte de l'application.
        val app = applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "anymusic/android")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "downloadProgress" -> {
                        askNotifications()
                        DownloadService.show(
                            app,
                            call.argument<String>("text") ?: "",
                            call.argument<Int>("percent"),
                        )
                        result.success(null)
                    }
                    "downloadDone" -> {
                        DownloadService.hide()
                        result.success(null)
                    }
                    "pickAudio" -> pickAudio(result)
                    else -> result.notImplemented()
                }
            }
    }

    // Sans cette autorisation (Android 13+), le téléchargement continue mais
    // sa notification reste invisible. Android cesse de demander après un refus.
    private var asked = false

    private fun askNotifications() {
        if (asked || isFinishing || isDestroyed || Build.VERSION.SDK_INT < 33) return
        asked = true
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(permission), NOTIFICATIONS)
        }
    }

    // Sélecteur du système : l'app ne lit que les fichiers choisis, sans
    // autorisation d'accès au stockage.
    private fun pickAudio(result: MethodChannel.Result) {
        pickResult?.success(null)
        pickResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/*", "application/ogg"))
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, PICK_AUDIO)
        } catch (e: ActivityNotFoundException) {
            pickResult = null
            result.error("no_picker", e.message, null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK_AUDIO) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pickResult ?: return
        pickResult = null
        val clip = data?.clipData
        val uris = when {
            resultCode != Activity.RESULT_OK || data == null -> emptyList()
            clip != null -> List(clip.itemCount) { clip.getItemAt(it).uri }
            else -> listOfNotNull(data.data)
        }
        if (uris.isEmpty()) return result.success(null)
        val app = applicationContext
        thread {
            val files = AudioImport.read(app, uris)
            runOnUiThread { result.success(files) }
        }
    }

    private companion object {
        const val PICK_AUDIO = 4208
        const val NOTIFICATIONS = 4209
    }
}
