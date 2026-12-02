package com.adilhanney.saber

import android.os.Bundle
import android.net.Uri
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors
import android.os.Handler
import android.os.Looper
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import android.content.Intent.FLAG_ACTIVITY_NEW_TASK

class MainActivity: FlutterActivity() {
    private val importExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.saberstudent.notes/import")
            .setMethodCallHandler { call, result ->
                if (call.method != "copyContentUri") {
                    result.notImplemented()
                } else {
                    val rawUri = call.argument<String>("uri")
                    if (rawUri == null || Uri.parse(rawUri).scheme != "content") {
                        result.error("invalid_uri", "Expected a content URI", null)
                    } else {
                        importExecutor.execute {
                            try {
                                val uri = Uri.parse(rawUri)
                                val displayName = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                                    if (cursor.moveToFirst()) cursor.getString(0) else null
                                }
                                var name = (displayName ?: "shared").substringAfterLast('/').substringAfterLast('\\')
                                    .replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_")
                                    .take(120).ifBlank { "shared" }
                                if (name == "." || name == "..") name = "shared"
                                if (!name.contains('.')) {
                                    val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(contentResolver.getType(uri))
                                    if (ext != null) name += ".$ext"
                                }
                                val directory = File(filesDir, "shared-imports/" + UUID.randomUUID())
                                check(directory.mkdirs())
                                val destination = File(directory, name)
                                try {
                                    val input = contentResolver.openInputStream(uri) ?: throw java.io.IOException("Cannot open shared content")
                                    input.use { source -> destination.outputStream().use { sink -> source.copyTo(sink) } }
                                } catch (e: Exception) {
                                    destination.delete()
                                    directory.delete()
                                    throw e
                                }
                                Handler(Looper.getMainLooper()).post { result.success(destination.absolutePath) }
                            } catch (e: Exception) {
                                Handler(Looper.getMainLooper()).post { result.error("import_failed", "Unable to read shared file", null) }
                            }
                        }
                    }
                }
            }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        if (intent.getIntExtra("org.chromium.chrome.extra.TASK_ID", -1) == this.taskId) {
            this.finish()
            intent.addFlags(FLAG_ACTIVITY_NEW_TASK);
            startActivity(intent);
        }
        super.onCreate(savedInstanceState)

        WindowCompat.setDecorFitsSystemWindows(window, false)

        val windowInsetsController = WindowCompat.getInsetsController(window, window.decorView)
        windowInsetsController.isAppearanceLightNavigationBars = true
    }
}
