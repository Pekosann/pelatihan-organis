package com.musicsheet.music_sheet

// "Share" / "Open with" target: PDFs and pictures sent from WhatsApp, Gmail, Files... are
// copied into the app's cache and handed to Flutter, which imports them in the Scan tab.
//   Flutter -> "takeShared"  : list of copied file paths (and forgets them)
//   Kotlin  -> "sharedReady" : new files arrived while the app was already open

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val pending = mutableListOf<String>()
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "musicsheet/share").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "takeShared") {
                    result.success(ArrayList(pending))
                    pending.clear()
                } else {
                    result.notImplemented()
                }
            }
        }
        collect(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (collect(intent)) channel?.invokeMethod("sharedReady", null)
    }

    /** Copy the shared files of [intent] into the cache. True if any were added. */
    private fun collect(intent: Intent?): Boolean {
        if (intent == null) return false
        val uris = mutableListOf<Uri>()
        when (intent.action) {
            Intent.ACTION_SEND -> streamExtra(intent)?.let { uris.add(it) }
            Intent.ACTION_SEND_MULTIPLE -> uris.addAll(streamListExtra(intent))
            Intent.ACTION_VIEW -> intent.data?.let { uris.add(it) }
            else -> return false
        }
        intent.action = null // a rotation / restart must not import the same files again
        val dir = File(cacheDir, "shared").apply { mkdirs() }
        var added = false
        for (uri in uris) {
            try {
                val name = safeName(displayName(uri) ?: "shared", contentResolver.getType(uri))
                val dest = File(dir, "${System.currentTimeMillis()}-$name")
                contentResolver.openInputStream(uri)?.use { input ->
                    dest.outputStream().use { input.copyTo(it) }
                } ?: continue
                pending.add(dest.absolutePath)
                added = true
            } catch (_: Exception) {
            }
        }
        return added
    }

    @Suppress("DEPRECATION")
    private fun streamExtra(i: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) i.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else i.getParcelableExtra(Intent.EXTRA_STREAM)

    @Suppress("DEPRECATION")
    private fun streamListExtra(i: Intent): List<Uri> =
        (if (Build.VERSION.SDK_INT >= 33) i.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else i.getParcelableArrayListExtra(Intent.EXTRA_STREAM)) ?: emptyList()

    private fun displayName(uri: Uri): String? {
        if (uri.scheme == "file") return uri.lastPathSegment
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    /** File name without path characters, with an extension that matches the type. */
    private fun safeName(name: String, mime: String?): String {
        var n = name.replace(Regex("[\\\\/:*?\"<>|]"), "_")
        val lower = n.lowercase()
        val hasExt = Regex("\\.[a-z0-9]{2,5}$").containsMatchIn(lower)
        if (!hasExt) {
            n += when {
                mime == "application/pdf" -> ".pdf"
                mime == "image/png" -> ".png"
                mime?.startsWith("image/heic") == true || mime?.startsWith("image/heif") == true -> ".heic"
                mime?.startsWith("image/") == true -> ".jpg"
                else -> ""
            }
        }
        return n
    }
}
