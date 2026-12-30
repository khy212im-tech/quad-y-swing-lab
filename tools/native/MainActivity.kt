package com.quady.swing_lab

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    private val frameExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "quad_y/swing_frame")
            .setMethodCallHandler { call, result ->
                if (call.method != "extractFrame") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                val timeMs = call.argument<Number>("timeMs")?.toLong()
                if (path.isNullOrBlank() || timeMs == null || timeMs < 0) {
                    result.error("invalid_arguments", "Expected local video path and nonnegative timestamp.", null)
                    return@setMethodCallHandler
                }
                frameExecutor.execute {
                    try {
                        val jpeg = extractFrame(path, timeMs)
                        runOnUiThread { result.success(jpeg) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("frame_extraction_failed", e.message, null) }
                    }
                }
            }
    }

    private fun extractFrame(path: String, timeMs: Long): ByteArray {
        val retriever = MediaMetadataRetriever()
        var original: Bitmap? = null
        var scaled: Bitmap? = null
        try {
            retriever.setDataSource(path)
            val bitmap = retriever.getFrameAtTime(timeMs * 1000L, MediaMetadataRetriever.OPTION_CLOSEST)
                ?: throw IllegalStateException("Video frame could not be decoded.")
            original = bitmap
            val ratio = minOf(1.0, 1280.0 / maxOf(bitmap.width, bitmap.height))
            val resized = if (ratio < 1.0) {
                Bitmap.createScaledBitmap(bitmap, (bitmap.width * ratio).roundToInt().coerceAtLeast(1),
                    (bitmap.height * ratio).roundToInt().coerceAtLeast(1), true)
            } else bitmap
            scaled = resized
            return ByteArrayOutputStream().use { stream ->
                check(resized.compress(Bitmap.CompressFormat.JPEG, 92, stream))
                stream.toByteArray()
            }
        } finally {
            if (scaled !== original) scaled?.recycle()
            original?.recycle()
            retriever.release()
        }
    }

    override fun onDestroy() {
        frameExecutor.shutdown()
        super.onDestroy()
    }
}
