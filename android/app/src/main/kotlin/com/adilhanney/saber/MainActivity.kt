package com.adilhanney.saber

import android.os.Bundle
import android.net.Uri
import android.content.Intent
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import android.widget.Toast
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import androidx.core.content.IntentCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import android.content.Intent.FLAG_ACTIVITY_NEW_TASK
import com.adilhanney.saber.formula.FormulaModelFiles
import com.adilhanney.saber.formula.FormulaRecognizer

class MainActivity: FlutterActivity() {
    private val importExecutor = Executors.newSingleThreadExecutor()

    // Let VIEW and SEND use the same background content-URI import path.
    // The original intent's temporary URI grant and ClipData are retained.
    private fun normalizePdfShare(original: Intent): Intent {
        if (original.action != Intent.ACTION_SEND ||
            !original.type.equals("application/pdf", ignoreCase = true)) return original
        val uri = IntentCompat.getParcelableExtra(original, Intent.EXTRA_STREAM, Uri::class.java)
            ?: return original
        if (uri.scheme != "content") return original
        return Intent(original).setAction(Intent.ACTION_VIEW).setDataAndType(uri, original.type)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.saberstudent.notes/storage")
            .setMethodCallHandler { call, result ->
                if (call.method == "availableBytes") {
                    try {
                        result.success(StatFs(filesDir.absolutePath).availableBytes)
                    } catch (e: Exception) {
                        result.error("storage_failed", e.message, null)
                    }
                } else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.saberstudent.notes/formula")
            .setMethodCallHandler { call, result ->
                if (call.method !in listOf("available", "download", "recognize")) {
                    result.notImplemented()
                } else {
                    importExecutor.execute {
                        try {
                            val value: Any = when (call.method) {
                                "available" -> FormulaModelFiles.available(applicationContext)
                                "download" -> { FormulaModelFiles.download(applicationContext); true }
                                else -> {
                                    check(FormulaModelFiles.available(applicationContext)) { "Model not installed or failed integrity check" }
                                    val raw = call.argument<List<List<List<Double>>>>("strokes") ?: emptyList()
                                    require(raw.size <= 200 && raw.sumOf { it.size } <= 50000)
                                    val strokes = raw.map { line -> line.map { p -> require(p.size == 2); p[0].toFloat() to p[1].toFloat() } }
                                    FormulaRecognizer.recognize(applicationContext, strokes).map { it.first }
                                }
                            }
                            Handler(Looper.getMainLooper()).post { result.success(value) }
                        } catch (e: Exception) {
                            Handler(Looper.getMainLooper()).post { result.error("formula_failed", e.message, null) }
                        }
                    }
                }
            }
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
                                val displayName = try {
                                    contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                                        val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                                        if (index >= 0 && cursor.moveToFirst()) cursor.getString(index) else null
                                    }
                                } catch (e: SecurityException) {
                                    throw e
                                } catch (_: Exception) {
                                    null
                                }
                                var name = (displayName ?: "shared").substringAfterLast('/').substringAfterLast('\\')
                                    .replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_")
                                    .take(80).ifBlank { "shared" }
                                if (name.isNotEmpty() && Character.isHighSurrogate(name.last())) name = name.dropLast(1)
                                if (name == "." || name == "..") name = "shared"
                                val mimeType = contentResolver.getType(uri)
                                if (mimeType.equals("application/pdf", ignoreCase = true) && !name.endsWith(".pdf", ignoreCase = true)) {
                                    name += ".pdf"
                                } else if (!name.contains('.')) {
                                    val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mimeType)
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
                                Handler(Looper.getMainLooper()).post {
                                    Toast.makeText(this, R.string.student_shared_file_read_error, Toast.LENGTH_LONG).show()
                                    result.error("import_failed", "Unable to read shared file", null)
                                }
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
        setIntent(normalizePdfShare(intent))
        super.onCreate(savedInstanceState)

        WindowCompat.setDecorFitsSystemWindows(window, false)

        val windowInsetsController = WindowCompat.getInsetsController(window, window.decorView)
        windowInsetsController.isAppearanceLightNavigationBars = true
    }

    override fun onNewIntent(intent: Intent) {
        val normalized = normalizePdfShare(intent)
        setIntent(normalized)
        super.onNewIntent(normalized)
    }
}
