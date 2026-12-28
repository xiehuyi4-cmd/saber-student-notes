package com.adilhanney.saber

import android.app.Activity
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import android.view.MotionEvent
import android.view.PointerIcon
import android.view.View
import android.view.ViewGroup
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterView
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
    private var suppressCursor = false
    private var cursorView: View? = null
    private var previousCursor: PointerIcon? = null

    private fun findSurface(view: View): View? {
        if (view is FlutterView) return view
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) {
                findSurface(view.getChildAt(i))?.let { return it }
            }
        }
        return null
    }

    private fun restoreCursor() {
        cursorView?.pointerIcon = previousCursor
        previousCursor = null
        cursorView = null
    }

    fun onHover(event: MotionEvent) {
        if (!suppressCursor || closed || event.pointerCount == 0) return
        val tool = event.getToolType(0)
        if (event.actionMasked == MotionEvent.ACTION_HOVER_EXIT ||
            (tool != MotionEvent.TOOL_TYPE_STYLUS && tool != MotionEvent.TOOL_TYPE_ERASER)) {
            restoreCursor()
        } else if (cursorView == null) {
            val surface = findSurface(activity.window.decorView) ?: return
            cursorView = surface
            previousCursor = surface.pointerIcon
            surface.pointerIcon = PointerIcon.getSystemIcon(activity, PointerIcon.TYPE_NULL)
        }
    }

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
            "penCursor" -> {
                suppressCursor = call.arguments == true
                if (!suppressCursor) restoreCursor()
                result.success(null)
            }
            "bars" -> {
                val window = activity.window
                val controller = WindowCompat.getInsetsController(window, window.decorView)
                if (call.arguments == true) {
                    controller.systemBarsBehavior =
                        WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                    controller.hide(WindowInsetsCompat.Type.systemBars())
                } else {
                    controller.show(WindowInsetsCompat.Type.systemBars())
                    controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_DEFAULT
                }
                result.success(null)
            }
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
