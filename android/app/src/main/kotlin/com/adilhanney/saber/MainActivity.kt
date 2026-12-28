package com.adilhanney.saber

import android.content.Intent
import android.content.Intent.FLAG_ACTIVITY_NEW_TASK
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import android.widget.Toast
import androidx.core.content.IntentCompat
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val tablet by lazy { TabletInk(this) }

    override fun dispatchGenericMotionEvent(event: android.view.MotionEvent): Boolean {
        tablet.onHover(event)
        return super.dispatchGenericMotionEvent(event)
    }

    override fun dispatchTouchEvent(event: android.view.MotionEvent): Boolean {
        tablet.onContact(event)
        return super.dispatchTouchEvent(event)
    }

    override fun onDestroy() {
        tablet.close()
        super.onDestroy()
    }

    private val lecture by lazy { LectureAudio(this) }

    override fun onStop() {
        tablet.releaseRate()
        lecture.finish()
        super.onStop()
    }
    private val importExecutor = Executors.newSingleThreadExecutor()

    // Let VIEW and SEND use the same background content-URI import path.
    // The original intent's temporary URI grant and ClipData are retained.
    private fun normalizePdfShare(original: Intent): Intent {
        if (original.action != Intent.ACTION_SEND ||
            !original.type.equals("application/pdf", ignoreCase = true)
        ) return original
        val uri = IntentCompat.getParcelableExtra(original, Intent.EXTRA_STREAM, Uri::class.java)
            ?: return original
        if (uri.scheme != "content") return original
        return Intent(original).setAction(Intent.ACTION_VIEW).setDataAndType(uri, original.type)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.saberstudent.notes/tablet")
            .setMethodCallHandler(tablet)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.saberstudent.notes/lecture")
            .setMethodCallHandler(lecture)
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
                                    contentResolver.query(
                                        uri,
                                        arrayOf(OpenableColumns.DISPLAY_NAME),
                                        null,
                                        null,
                                        null
                                    )?.use { cursor ->
                                        val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                                        if (index >= 0 && cursor.moveToFirst()) cursor.getString(index) else null
                                    }
                                } catch (e: SecurityException) {
                                    throw e
                                } catch (_: Exception) {
                                    null
                                }
                                var name = (displayName ?: "shared")
                                    .substringAfterLast('/')
                                    .substringAfterLast('\\')
                                    .replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_")
                                    .take(80)
                                    .ifBlank { "shared" }
                                if (name.isNotEmpty() && Character.isHighSurrogate(name.last())) {
                                    name = name.dropLast(1)
                                }
                                if (name == "." || name == "..") name = "shared"
                                val mimeType = contentResolver.getType(uri)
                                if (mimeType.equals("application/pdf", ignoreCase = true) &&
                                    !name.endsWith(".pdf", ignoreCase = true)
                                ) {
                                    name += ".pdf"
                                } else if (!name.contains('.')) {
                                    val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mimeType)
                                    if (ext != null) name += ".$ext"
                                }
                                val directory = File(filesDir, "shared-imports/" + UUID.randomUUID())
                                check(directory.mkdirs())
                                val destination = File(directory, name)
                                try {
                                    val input = contentResolver.openInputStream(uri)
                                        ?: throw java.io.IOException("Cannot open shared content")
                                    input.use { source ->
                                        destination.outputStream().use { sink -> source.copyTo(sink) }
                                    }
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
            intent.addFlags(FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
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
