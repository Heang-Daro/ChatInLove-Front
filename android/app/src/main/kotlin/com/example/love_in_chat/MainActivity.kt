package com.example.love_in_chat

import android.app.Activity
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.util.Rational
import androidx.annotation.OptIn
import androidx.core.content.ContextCompat
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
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
        private const val MEDIA_COMPRESS_CHANNEL = "com.example.love_in_chat/media_compress"
        private const val LIVE_LOCATION_CHANNEL = "com.example.love_in_chat/live_location"
        private const val PICK_FILE_REQUEST_CODE = 4102
        private const val ACTION_PIP_TOGGLE_MUTE = "com.example.love_in_chat.ACTION_PIP_TOGGLE_MUTE"
        private const val ACTION_PIP_HANGUP = "com.example.love_in_chat.ACTION_PIP_HANGUP"
        private const val PIP_MUTE_REQUEST_CODE = 5101
        private const val PIP_HANGUP_REQUEST_CODE = 5102
    }

    private var isCallActiveForPip = false
    private var isVideoCallForPip = false
    private var isMutedForPip = false
    private var activeCallId: String? = null
    private var activeCallTitle: String = "In Love"
    private var lastPipAspect: Rational = Rational(3, 4)
    private var isCallAudioConfigured = false
    private var savedAudioMode: Int? = null
    private var callAudioFocusRequest: AudioFocusRequest? = null
    private var isPipReceiverRegistered = false
    private var pipChannel: MethodChannel? = null
    private var pendingFileResult: MethodChannel.Result? = null

    private val pipActionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                ACTION_PIP_TOGGLE_MUTE -> {
                    isMutedForPip = !isMutedForPip
                    CallConnectionService.setCallMuted(activeCallId, isMutedForPip)
                    refreshPipParams()
                    runOnUiThread {
                        pipChannel?.invokeMethod("toggleMuteFromPip", isMutedForPip)
                    }
                }
                ACTION_PIP_HANGUP -> {
                    runOnUiThread {
                        pipChannel?.invokeMethod("hangupFromNotification", null)
                    }
                }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PIP_CHANNEL)
        OngoingCallForegroundService.onHangupRequested = {
            runOnUiThread {
                pipChannel?.invokeMethod("hangupFromNotification", null)
            }
        }
        CallConnectionService.onHangupRequested = {
            runOnUiThread {
                pipChannel?.invokeMethod("hangupFromNotification", null)
            }
        }
        CallConnectionService.onMuteStateChanged = { muted ->
            if (isCallActiveForPip && muted != isMutedForPip) {
                isMutedForPip = muted
                refreshPipParams()
                runOnUiThread {
                    pipChannel?.invokeMethod("toggleMuteFromPip", muted)
                }
            }
        }
        if (!isPipReceiverRegistered) {
            val filter = IntentFilter().apply {
                addAction(ACTION_PIP_TOGGLE_MUTE)
                addAction(ACTION_PIP_HANGUP)
            }
            ContextCompat.registerReceiver(
                this,
                pipActionReceiver,
                filter,
                ContextCompat.RECEIVER_NOT_EXPORTED,
            )
            isPipReceiverRegistered = true
        }

        pipChannel!!
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enableCallPip" -> {
                        val isVideo = call.argument<Boolean>("isVideo") ?: true
                        val muted = call.argument<Boolean>("muted") ?: isMutedForPip
                        val title = call.argument<String>("title")
                        val callId = call.argument<String>("callId")
                        val numerator = (call.argument<Int>("numerator") ?: 3).coerceAtLeast(1)
                        val denominator = (call.argument<Int>("denominator") ?: 4).coerceAtLeast(1)
                        isCallActiveForPip = true
                        isVideoCallForPip = isVideo
                        isMutedForPip = muted
                        if (!title.isNullOrBlank()) activeCallTitle = title
                        if (!callId.isNullOrBlank()) activeCallId = callId
                        lastPipAspect = safePipAspect(numerator, denominator)
                        configureCallAudio()
                        refreshPipParams()
                        result.success(true)
                    }

                    "updatePipState" -> {
                        call.argument<Boolean>("isVideo")?.let { isVideoCallForPip = it }
                        call.argument<Boolean>("muted")?.let {
                            isMutedForPip = it
                            CallConnectionService.setCallMuted(activeCallId, it)
                        }
                        call.argument<String>("title")?.takeIf { it.isNotBlank() }?.let {
                            activeCallTitle = it
                        }
                        call.argument<String>("callId")?.takeIf { it.isNotBlank() }?.let {
                            activeCallId = it
                        }
                        val num = call.argument<Int>("numerator")
                        val den = call.argument<Int>("denominator")
                        if (num != null && den != null && num > 0 && den > 0) {
                            lastPipAspect = safePipAspect(num, den)
                        }
                        refreshPipParams()
                        result.success(true)
                    }

                    "enterPipNow" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !hasPipFeature()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val isVideo = call.argument<Boolean>("isVideo") ?: true
                        call.argument<Boolean>("muted")?.let { isMutedForPip = it }
                        call.argument<String>("title")?.takeIf { it.isNotBlank() }?.let {
                            activeCallTitle = it
                        }
                        isCallActiveForPip = true
                        isVideoCallForPip = isVideo
                        if (!isVideoCallForPip) {
                            refreshPipParams()
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val numerator = (call.argument<Int>("numerator") ?: 3).coerceAtLeast(1)
                        val denominator = (call.argument<Int>("denominator") ?: 4).coerceAtLeast(1)
                        lastPipAspect = safePipAspect(numerator, denominator)
                        val entered = enterPictureInPictureMode(
                            buildPipParams(lastPipAspect, autoEnter = true),
                        )
                        result.success(entered)
                    }

                    "disableAutoPip" -> {
                        isVideoCallForPip = false
                        isCallActiveForPip = call.argument<Boolean>("keepCallActive") ?: false
                        refreshPipParams()
                        result.success(true)
                    }

                    "startOngoingCall" -> {
                        val callId = call.argument<String>("callId")
                        val callerName = call.argument<String>("title") ?: "In Love"
                        val statusText = call.argument<String>("status") ?: "Calling…"
                        val connected = call.argument<Boolean>("connected") ?: false
                        val startedAtMs = call.argument<Number>("startedAtMs")?.toLong() ?: 0L
                        val isVideo = call.argument<Boolean>("isVideo")
                        val muted = call.argument<Boolean>("muted")

                        isCallActiveForPip = true
                        activeCallTitle = callerName
                        if (!callId.isNullOrBlank()) {
                            activeCallId = callId
                        }
                        if (isVideo != null) {
                            isVideoCallForPip = isVideo
                        }
                        if (muted != null) {
                            isMutedForPip = muted
                        }
                        configureCallAudio()
                        refreshPipParams()

                        val resolvedCallId = activeCallId ?: "ongoing_call"
                        CallConnectionService.startOrUpdateCall(
                            this,
                            resolvedCallId,
                            callerName,
                            isVideoCallForPip,
                            connected,
                        )
                        if (connected) {
                            CallConnectionService.setCallConnected(resolvedCallId)
                        }
                        CallConnectionService.setCallMuted(resolvedCallId, isMutedForPip)

                        val svcIntent = Intent(
                            this,
                            OngoingCallForegroundService::class.java,
                        ).apply {
                            action = OngoingCallForegroundService.ACTION_START_OR_UPDATE
                            putExtra(OngoingCallForegroundService.EXTRA_CALLER_NAME, callerName)
                            putExtra(OngoingCallForegroundService.EXTRA_STATUS_TEXT, statusText)
                            putExtra(OngoingCallForegroundService.EXTRA_IS_CONNECTED, connected)
                            putExtra(OngoingCallForegroundService.EXTRA_STARTED_AT_MS, startedAtMs)
                        }
                        try {
                            ContextCompat.startForegroundService(this, svcIntent)
                        } catch (_: Exception) {
                            try {
                                startService(svcIntent)
                            } catch (_: Exception) {
                            }
                        }
                        result.success(true)
                    }

                    "stopOngoingCall" -> {
                        stopOngoingCallService()
                        CallConnectionService.endCall(activeCallId)
                        if (!isCallActiveForPip) {
                            restoreNormalAudio()
                        }
                        result.success(true)
                    }

                    "endCallPip" -> {
                        isCallActiveForPip = false
                        isVideoCallForPip = false
                        isMutedForPip = false
                        stopOngoingCallService()
                        CallConnectionService.endCall(activeCallId)
                        activeCallId = null
                        restoreNormalAudio()
                        val exitPip = call.argument<Boolean>("exitPip") ?: true
                        refreshPipParams()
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
                    val filePath = call.argument<String>("filePath")
                    val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                    if (url.isNullOrBlank() && filePath.isNullOrBlank()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val data = extractOrGetCachedThumbnail(
                                url = url,
                                filePath = filePath,
                                headers = headers,
                            )
                            runOnUiThread { result.success(data) }
                        } catch (_: Exception) {
                            runOnUiThread { result.success(null) }
                        }
                    }.start()
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_COMPRESS_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "compressVideo") {
                    val inputPath = call.argument<String>("inputPath")
                    val outputPath = call.argument<String>("outputPath")
                    if (inputPath.isNullOrBlank() || outputPath.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "inputPath and outputPath are required", null)
                        return@setMethodCallHandler
                    }
                    compressVideoWithMedia3(inputPath, outputPath, result)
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
        url: String?,
        filePath: String?,
        headers: Map<String, String>,
    ): Map<String, Any>? {
        val cacheKey = if (!filePath.isNullOrBlank()) "file:$filePath" else "url:$url"
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(cacheKey.toByteArray(Charsets.UTF_8))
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
            if (!filePath.isNullOrBlank()) {
                retriever.setDataSource(filePath)
            } else if (!url.isNullOrBlank()) {
                retriever.setDataSource(url, headers)
            } else {
                return null
            }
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

    @OptIn(UnstableApi::class)
    private fun compressVideoWithMedia3(
        inputPath: String,
        outputPath: String,
        result: MethodChannel.Result,
    ) {
        val inputFile = File(inputPath)
        if (!inputFile.exists()) {
            result.error("MISSING_INPUT", "Input video not found", null)
            return
        }
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()
        if (outFile.exists()) outFile.delete()

        var shortSide = 0
        val probe = MediaMetadataRetriever()
        try {
            probe.setDataSource(inputPath)
            val w = probe.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val h = probe.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            if (w > 0 && h > 0) shortSide = minOf(w, h)
        } catch (_: Exception) {
        } finally {
            try {
                probe.release()
            } catch (_: Exception) {
            }
        }

        val videoEffects = if (shortSide > 720) {
            listOf(Presentation.createForShortSide(720))
        } else {
            emptyList()
        }

        val mediaItem = MediaItem.fromUri(Uri.fromFile(inputFile))
        val editedMediaItem = EditedMediaItem.Builder(mediaItem)
            .setEffects(Effects(emptyList(), videoEffects))
            .build()

        Handler(Looper.getMainLooper()).post {
            var completed = false
            val transformer = Transformer.Builder(this)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        if (completed) return
                        completed = true
                        result.success(outputPath)
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException,
                    ) {
                        if (completed) return
                        completed = true
                        if (outFile.exists()) outFile.delete()
                        result.error(
                            "VIDEO_COMPRESS_FAILED",
                            exportException.message ?: "Media3 compression failed",
                            null,
                        )
                    }
                })
                .build()

            transformer.start(editedMediaItem, outputPath)
        }
    }

    private fun configureCallAudio() {
        volumeControlStream = AudioManager.STREAM_VOICE_CALL
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        if (!isCallAudioConfigured) {
            savedAudioMode = audioManager.mode
            isCallAudioConfigured = true
        }
        if (audioManager.mode != AudioManager.MODE_IN_COMMUNICATION) {
            try {
                audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
            } catch (_: Exception) {
            }
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                if (callAudioFocusRequest == null) {
                    val attrs = AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                    callAudioFocusRequest = AudioFocusRequest.Builder(
                        AudioManager.AUDIOFOCUS_GAIN_TRANSIENT,
                    )
                        .setAudioAttributes(attrs)
                        .setAcceptsDelayedFocusGain(true)
                        .build()
                }
                callAudioFocusRequest?.let { audioManager.requestAudioFocus(it) }
            } else {
                @Suppress("DEPRECATION")
                audioManager.requestAudioFocus(
                    null,
                    AudioManager.STREAM_VOICE_CALL,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT,
                )
            }
        } catch (_: Exception) {
        }
    }

    private fun restoreNormalAudio() {
        volumeControlStream = AudioManager.USE_DEFAULT_STREAM_TYPE
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                callAudioFocusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
            } else {
                @Suppress("DEPRECATION")
                audioManager.abandonAudioFocus(null)
            }
        } catch (_: Exception) {
        }
        callAudioFocusRequest = null
        if (isCallAudioConfigured) {
            try {
                @Suppress("DEPRECATION")
                audioManager.isSpeakerphoneOn = false
                audioManager.mode = savedAudioMode ?: AudioManager.MODE_NORMAL
            } catch (_: Exception) {
            }
            savedAudioMode = null
            isCallAudioConfigured = false
        }
    }

    private fun stopOngoingCallService() {
        val svcIntent = Intent(
            this,
            OngoingCallForegroundService::class.java,
        ).apply {
            action = OngoingCallForegroundService.ACTION_STOP
        }
        try {
            stopService(svcIntent)
        } catch (_: Exception) {
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra("expandCall", false)) {
            intent.removeExtra("expandCall")
            runOnUiThread {
                pipChannel?.invokeMethod("expandCallFromNotification", null)
            }
        }
    }

    override fun onDestroy() {
        restoreNormalAudio()
        OngoingCallForegroundService.onHangupRequested = null
        CallConnectionService.onHangupRequested = null
        CallConnectionService.onMuteStateChanged = null
        if (isPipReceiverRegistered) {
            try {
                unregisterReceiver(pipActionReceiver)
            } catch (_: Exception) {
            }
            isPipReceiverRegistered = false
        }
        pipChannel = null
        super.onDestroy()
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        runOnUiThread {
            pipChannel?.invokeMethod("onPipModeChanged", isInPictureInPictureMode)
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (isCallActiveForPip &&
            isVideoCallForPip &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            Build.VERSION.SDK_INT < Build.VERSION_CODES.S &&
            !isInPictureInPictureMode &&
            hasPipFeature()
        ) {
            enterPictureInPictureMode(buildPipParams(lastPipAspect, autoEnter = false))
        }
    }

    private fun refreshPipParams() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && hasPipFeature()) {
            try {
                setPictureInPictureParams(
                    buildPipParams(
                        lastPipAspect,
                        autoEnter = isCallActiveForPip && isVideoCallForPip,
                    ),
                )
            } catch (_: Exception) {
            }
        }
    }

    private fun buildPipParams(aspect: Rational, autoEnter: Boolean): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(aspect)

        if (isCallActiveForPip) {
            val muteIntent = Intent(ACTION_PIP_TOGGLE_MUTE).setPackage(packageName)
            val mutePending = PendingIntent.getBroadcast(
                this,
                PIP_MUTE_REQUEST_CODE,
                muteIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val muteTitle = if (isMutedForPip) "Unmute" else "Mute"
            val muteIconRes = if (isMutedForPip) {
                R.drawable.ic_pip_mic_off
            } else {
                R.drawable.ic_pip_mic_on
            }
            val muteAction = RemoteAction(
                Icon.createWithResource(this, muteIconRes),
                muteTitle,
                muteTitle,
                mutePending,
            )

            val hangupIntent = Intent(ACTION_PIP_HANGUP).setPackage(packageName)
            val hangupPending = PendingIntent.getBroadcast(
                this,
                PIP_HANGUP_REQUEST_CODE,
                hangupIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val hangupAction = RemoteAction(
                Icon.createWithResource(this, R.drawable.ic_pip_call_end),
                "End call",
                "End call",
                hangupPending,
            )
            builder.setActions(listOf(muteAction, hangupAction))
        } else {
            builder.setActions(emptyList())
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoEnter)
            builder.setSeamlessResizeEnabled(isCallActiveForPip && isVideoCallForPip)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && isCallActiveForPip) {
            builder.setTitle(activeCallTitle)
        }
        return builder.build()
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
