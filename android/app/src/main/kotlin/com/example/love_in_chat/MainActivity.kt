package com.example.love_in_chat

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.util.Rational
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    companion object {
        private const val PIP_CHANNEL = "com.example.love_in_chat/pip"
        private const val FILE_PICKER_CHANNEL = "com.example.love_in_chat/file_picker"
        private const val VIDEO_THUMB_CHANNEL = "com.example.love_in_chat/video_thumb"
        private const val LIVE_LOCATION_CHANNEL = "com.example.love_in_chat/live_location"
        private const val PICK_FILE_REQUEST_CODE = 4102
    }

    private var isCallActiveForPip = false
    private var pendingFileResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PIP_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enableCallPip" -> {
                        isCallActiveForPip = true
                        val numerator = (call.argument<Int>("numerator") ?: 3).coerceAtLeast(1)
                        val denominator = (call.argument<Int>("denominator") ?: 4).coerceAtLeast(1)
                        val aspect = safePipAspect(numerator, denominator)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && hasPipFeature()) {
                            val params = PictureInPictureParams.Builder()
                                .setAspectRatio(aspect)
                                .setAutoEnterEnabled(true)
                                .build()
                            setPictureInPictureParams(params)
                        }
                        result.success(true)
                    }

                    "enterPipNow" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !hasPipFeature()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        isCallActiveForPip = true
                        val numerator = (call.argument<Int>("numerator") ?: 3).coerceAtLeast(1)
                        val denominator = (call.argument<Int>("denominator") ?: 4).coerceAtLeast(1)
                        val builder = PictureInPictureParams.Builder()
                            .setAspectRatio(safePipAspect(numerator, denominator))
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            builder.setAutoEnterEnabled(true)
                        }
                        result.success(enterPictureInPictureMode(builder.build()))
                    }

                    "endCallPip" -> {
                        isCallActiveForPip = false
                        val exitPip = call.argument<Boolean>("exitPip") ?: true
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && hasPipFeature()) {
                            val params = PictureInPictureParams.Builder()
                                .setAutoEnterEnabled(false)
                                .build()
                            setPictureInPictureParams(params)
                        }
                        if (exitPip &&
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            isInPictureInPictureMode
                        ) {
                            val intent = Intent(this, MainActivity::class.java).apply {
                                flags = Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                                    Intent.FLAG_ACTIVITY_SINGLE_TOP
                            }
                            startActivity(intent)
                        }
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FILE_PICKER_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "pickFile") {
                    if (pendingFileResult != null) {
                        result.error("ALREADY_ACTIVE", "File picker is already open", null)
                        return@setMethodCallHandler
                    }
                    pendingFileResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, PICK_FILE_REQUEST_CODE)
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VIDEO_THUMB_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "getVideoThumbnail") {
                    val url = call.argument<String>("url")
                    val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                    if (url.isNullOrBlank()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val data = extractOrGetCachedThumbnail(url, headers)
                            runOnUiThread { result.success(data) }
                        } catch (_: Exception) {
                            runOnUiThread { result.success(null) }
                        }
                    }.start()
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LIVE_LOCATION_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startLiveLocation" -> {
                        val svcIntent = Intent(
                            this,
                            LiveLocationForegroundService::class.java,
                        ).apply {
                            action = LiveLocationForegroundService.ACTION_START
                            putExtra(
                                LiveLocationForegroundService.EXTRA_REST_URL,
                                call.argument<String>("restUrl") ?: "",
                            )
                            putExtra(
                                LiveLocationForegroundService.EXTRA_ACCESS_TOKEN,
                                call.argument<String>("accessToken") ?: "",
                            )
                            putExtra(
                                LiveLocationForegroundService.EXTRA_CONVERSATION_ID,
                                call.argument<String>("conversationId") ?: "",
                            )
                            putExtra(
                                LiveLocationForegroundService.EXTRA_SESSION_ID,
                                call.argument<String>("sessionId") ?: "",
                            )
                            putExtra(
                                LiveLocationForegroundService.EXTRA_EXPIRES_AT_MS,
                                call.argument<Number>("expiresAtMs")?.toLong() ?: 0L,
                            )
                            putExtra(
                                LiveLocationForegroundService.EXTRA_CHAT_TITLE,
                                call.argument<String>("chatTitle") ?: "Chat",
                            )
                        }
                        ContextCompat.startForegroundService(this, svcIntent)
                        result.success(true)
                    }

                    "updateToken" -> {
                        val svcIntent = Intent(
                            this,
                            LiveLocationForegroundService::class.java,
                        ).apply {
                            action = LiveLocationForegroundService.ACTION_UPDATE_TOKEN
                            putExtra(
                                LiveLocationForegroundService.EXTRA_ACCESS_TOKEN,
                                call.argument<String>("accessToken") ?: "",
                            )
                        }
                        startService(svcIntent)
                        result.success(true)
                    }

                    "stopLiveLocation" -> {
                        val svcIntent = Intent(
                            this,
                            LiveLocationForegroundService::class.java,
                        ).apply {
                            action = LiveLocationForegroundService.ACTION_STOP
                        }
                        startService(svcIntent)
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == PICK_FILE_REQUEST_CODE) {
            val pending = pendingFileResult
            pendingFileResult = null
            if (pending == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                pending.success(null)
                return
            }
            Thread {
                try {
                    val fileInfo = copyUriToCache(uri)
                    runOnUiThread { pending.success(fileInfo) }
                } catch (e: Exception) {
                    runOnUiThread {
                        pending.error("FILE_PICK_ERROR", e.message, null)
                    }
                }
            }.start()
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun copyUriToCache(uri: Uri): Map<String, String> {
        var displayName = "file_${System.currentTimeMillis()}"
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val queried = cursor.getString(idx)
                        if (!queried.isNullOrBlank()) {
                            displayName = queried
                        }
                    }
                }
            }
        val safeName = File(displayName).name
            .replace(Regex("""[\\/:*?"<>|]"""), "_")
            .ifBlank { "file_${System.currentTimeMillis()}" }
        val folder = File(cacheDir, "picked_files/${System.currentTimeMillis()}").apply {
            mkdirs()
        }
        val destFile = File(folder, safeName)
        contentResolver.openInputStream(uri)?.use { input ->
            FileOutputStream(destFile).use { output ->
                input.copyTo(output)
            }
        } ?: throw IllegalStateException("Unable to read selected file")
        return mapOf(
            "path" to destFile.absolutePath,
            "name" to safeName,
        )
    }

    private fun extractOrGetCachedThumbnail(
        url: String,
        headers: Map<String, String>,
    ): Map<String, Any>? {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(url.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
            .take(24)

        val thumbDir = File(cacheDir, "video_thumbs").apply { mkdirs() }
        val thumbFile = File(thumbDir, "$digest.jpg")
        val durFile = File(thumbDir, "$digest.dur")

        if (thumbFile.exists() && thumbFile.length() > 0L) {
            val cachedDur = if (durFile.exists()) {
                durFile.readText().trim().toLongOrNull() ?: 0L
            } else {
                0L
            }
            return mapOf(
                "path" to thumbFile.absolutePath,
                "durationMs" to cachedDur,
            )
        }

        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(url, headers)
            val durationMs = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L

            val rawFrame = retriever.getFrameAtTime(
                0L,
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
            ) ?: return null

            val maxDim = 640
            val bitmap = if (rawFrame.width > maxDim || rawFrame.height > maxDim) {
                val ratio = minOf(
                    maxDim.toFloat() / rawFrame.width,
                    maxDim.toFloat() / rawFrame.height,
                )
                val targetW = (rawFrame.width * ratio).toInt().coerceAtLeast(1)
                val targetH = (rawFrame.height * ratio).toInt().coerceAtLeast(1)
                Bitmap.createScaledBitmap(rawFrame, targetW, targetH, true).also {
                    if (it !== rawFrame) rawFrame.recycle()
                }
            } else {
                rawFrame
            }

            FileOutputStream(thumbFile).use { out ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, 82, out)
            }
            bitmap.recycle()
            durFile.writeText(durationMs.toString())

            return mapOf(
                "path" to thumbFile.absolutePath,
                "durationMs" to durationMs,
            )
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (isCallActiveForPip &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            Build.VERSION.SDK_INT < Build.VERSION_CODES.S &&
            !isInPictureInPictureMode &&
            hasPipFeature()
        ) {
            val params = PictureInPictureParams.Builder()
                .setAspectRatio(Rational(3, 4))
                .build()
            enterPictureInPictureMode(params)
        }
    }

    private fun hasPipFeature(): Boolean =
        packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private fun safePipAspect(numerator: Int, denominator: Int): Rational {
        val ratio = numerator.toDouble() / denominator.toDouble()
        return when {
            ratio < 0.45 -> Rational(9, 20)
            ratio > 2.35 -> Rational(20, 9)
            else -> Rational(numerator, denominator)
        }
    }
}
