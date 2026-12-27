package com.adilhanney.saber

import android.app.Activity
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import android.view.MotionEvent
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** Only request higher refresh during pen contact. The OS may choose a lower rate. */
class TabletInk(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val handler = Handler(Looper.getMainLooper())
    private val release = Runnable { releaseRate() }
    private var enabled = false
    private var priorRate: Float? = null
    private val executor = Executors.newSingleThreadExecutor()
    private val reader = lazy { TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build()) }
    @Volatile private var closed = false

    @Suppress("DEPRECATION")
    fun onContact(event: MotionEvent) {
        if (!enabled || closed) return
        if (event.actionMasked != MotionEvent.ACTION_DOWN &&
            event.actionMasked != MotionEvent.ACTION_POINTER_DOWN) return
        val kind = event.getToolType(event.actionIndex)
        if (kind != MotionEvent.TOOL_TYPE_STYLUS && kind != MotionEvent.TOOL_TYPE_ERASER) return
        activity.window.decorView.requestUnbufferedDispatch(event)
        handler.removeCallbacks(release)
        if (priorRate == null) {
            val display = activity.windowManager.defaultDisplay
            val active = display.mode
            val fastest = display.supportedModes.filter {
                it.physicalWidth == active.physicalWidth && it.physicalHeight == active.physicalHeight
            }.maxOfOrNull { it.refreshRate } ?: return
            val window = activity.window
            priorRate = window.attributes.preferredRefreshRate
            window.attributes = window.attributes.apply { preferredRefreshRate = fastest }
        }
        handler.postDelayed(release, 5000)
    }

    fun releaseRate() {
        handler.removeCallbacks(release)
        val old = priorRate ?: return
        val window = activity.window
        window.attributes = window.attributes.apply { preferredRefreshRate = old }
        priorRate = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ink" -> {
                enabled = call.arguments == true
                if (!enabled) releaseRate()
                result.success(null)
            }
            "read" -> {
                val bytes = call.arguments as? ByteArray
                if (bytes == null || closed) {
                    result.error("no_page", "Missing page", null)
                    return
                }
                executor.execute {
                    try {
                        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                            ?: error("Could not decode page")
                        val w = bitmap.width.toDouble()
                        val h = bitmap.height.toDouble()
                        handler.post {
                            if (closed) {
                                bitmap.recycle()
                                return@post
                            }
                            try {
                                reader.value.process(InputImage.fromBitmap(bitmap, 0))
                                    .addOnSuccessListener { doc ->
                                        val data = doc.textBlocks.flatMap { it.lines }.mapNotNull { line ->
                                            val box = line.boundingBox ?: return@mapNotNull null
                                            listOf(line.text, box.left/w, box.top/h, box.right/w, box.bottom/h)
                                        }
                                        if (!closed) result.success(data)
                                    }
                                    .addOnFailureListener { if (!closed) result.error("read", it.message, null) }
                                    .addOnCompleteListener { bitmap.recycle() }
                            } catch (error: Exception) {
                                bitmap.recycle()
                                result.error("read", error.message, null)
                            }
                        }
                    } catch (error: Exception) {
                        handler.post { if (!closed) result.error("decode", error.message, null) }
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    fun close() {
        closed = true
        releaseRate()
        if (reader.isInitialized()) reader.value.close()
        executor.shutdown()
    }
}
