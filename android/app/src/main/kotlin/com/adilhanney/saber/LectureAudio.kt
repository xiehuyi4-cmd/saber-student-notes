package com.adilhanney.saber

import android.content.Context
import android.media.MediaPlayer
import android.media.MediaRecorder
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Only foreground, user-initiated recordings. No shared-storage permission. */
class LectureAudio(private val context: Context) : MethodChannel.MethodCallHandler {
    private var recorder: MediaRecorder? = null
    private var player: MediaPlayer? = null
    private var pending: File? = null

    fun finish(): Boolean {
        player?.release()
        player = null
        val active = recorder ?: return true
        recorder = null
        return try {
            active.stop()
            true
        } catch (_: RuntimeException) {
            pending?.delete()
            false
        } finally {
            active.release()
            pending = null
        }
    }

    @Suppress("DEPRECATION")
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            if (call.method == "stop") {
                result.success(finish())
                return
            }
            if (call.method == "position") {
                result.success(player?.let { if (it.isPlaying) it.currentPosition else -1 } ?: -1)
                return
            }
            val id = call.argument<String>("id") ?: ""
            require(id.matches(Regex("[a-f0-9]{32}")))
            val dir = File(context.noBackupFilesDir, "lecture")
            dir.mkdirs()
            val file = File(dir, "$id.m4a")
            when (call.method) {
                "record" -> {
                    check(recorder == null && !file.exists())
                    finish()
                    val r = MediaRecorder()
                    recorder = r
                    pending = file
                    r.setAudioSource(MediaRecorder.AudioSource.MIC)
                    r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                    r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                    r.setAudioSamplingRate(44100)
                    r.setAudioEncodingBitRate(64000)
                    r.setOutputFile(file.absolutePath)
                    r.prepare()
                    r.start()
                    result.success(true)
                }
                "play" -> {
                    check(recorder == null && file.isFile)
                    finish()
                    val p = MediaPlayer()
                    player = p
                    p.setDataSource(file.absolutePath)
                    p.prepare()
                    val ms = call.argument<Int>("offset") ?: 0
                    p.seekTo(ms.coerceIn(0, maxOf(0, p.duration - 1)))
                    p.start()
                    result.success(p.duration)
                }
                "delete" -> {
                    check(recorder == null)
                    finish()
                    result.success(!file.exists() || file.delete())
                }
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            finish()
            result.error("lecture", "Audio device or local clip unavailable", null)
        }
    }
}
