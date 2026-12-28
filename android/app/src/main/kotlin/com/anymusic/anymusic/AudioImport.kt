package com.anymusic.anymusic

import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File
import java.io.IOException
import java.security.DigestInputStream
import java.security.MessageDigest
import java.util.UUID

/** Copie les musiques choisies dans le cache de l'app et lit leurs métadonnées. */
object AudioImport {
    /** Une entrée par fichier ; sans clé `path` quand il est illisible. */
    fun read(context: Context, uris: List<Uri>): List<Map<String, Any?>> {
        val directory = File(context.cacheDir, "import")
        directory.deleteRecursively()
        directory.mkdirs()
        return uris.map { uri ->
            val copy = File(directory, UUID.randomUUID().toString())
            try {
                val hash = copyTo(context, uri, copy)
                mapOf("path" to copy.path, "hash" to hash, "name" to nameOf(context, uri)) +
                    tagsOf(copy)
            } catch (e: IOException) {
                copy.delete()
                emptyMap()
            } catch (e: RuntimeException) {
                // Fournisseur de fichiers défaillant ou accès retiré.
                copy.delete()
                emptyMap()
            }
        }
    }

    private fun copyTo(context: Context, uri: Uri, target: File): String {
        val digest = MessageDigest.getInstance("SHA-1")
        val input = context.contentResolver.openInputStream(uri) ?: throw IOException("vide")
        DigestInputStream(input, digest).use { source ->
            target.outputStream().use { source.copyTo(it, 64 * 1024) }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun nameOf(context: Context, uri: Uri): String? =
        context.contentResolver
            .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }

    private fun tagsOf(file: File): Map<String, Any?> {
        val reader = MediaMetadataRetriever()
        return try {
            reader.setDataSource(file.path)
            mapOf(
                "title" to reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE),
                "artist" to (
                    reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST)
                        ?: reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST)
                    ),
                "album" to reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM),
                "year" to (
                    reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_YEAR)
                        ?: reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DATE)
                    ),
                "durationMs" to reader
                    .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toIntOrNull(),
                "bitrate" to reader
                    .extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toIntOrNull(),
                "cover" to reader.embeddedPicture,
            )
        } catch (e: RuntimeException) {
            // Format sans métadonnées lisibles : le nom du fichier servira.
            emptyMap()
        } finally {
            reader.release()
        }
    }
}
