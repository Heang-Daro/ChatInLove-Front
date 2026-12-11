package com.example.love_in_chat

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

/**
 * Keeps active calls alive when the user navigates to the Home Screen and
 * posts a `CallStyle.forOngoingCall` notification so Android / ColorOS Fluid
 * Cloud renders an ongoing call pill near the camera cutout instead of
 * covering the Home Screen with an audio-only PiP window.
 */
class OngoingCallForegroundService : Service() {

    companion object {
        const val ACTION_START_OR_UPDATE =
            "com.example.love_in_chat.action.ONGOING_CALL_START"
        const val ACTION_STOP =
            "com.example.love_in_chat.action.ONGOING_CALL_STOP"
        const val ACTION_HANGUP_FROM_NOTIFICATION =
            "com.example.love_in_chat.action.ONGOING_CALL_HANGUP"

        const val EXTRA_CALLER_NAME = "callerName"
        const val EXTRA_STATUS_TEXT = "statusText"
        const val EXTRA_IS_CONNECTED = "isConnected"
        const val EXTRA_STARTED_AT_MS = "startedAtMs"

        private const val CHANNEL_ID = "ongoing_active_call_channel"
        private const val NOTIFICATION_ID = 49220

        @Volatile
        var onHangupRequested: (() -> Unit)? = null
    }

    private var callerName: String = "In Love"
    private var statusText: String = "Calling…"
    private var isConnected: Boolean = false
    private var startedAtMs: Long = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                clearOngoingNotification()
                stopSelf()
                return START_NOT_STICKY
            }

            ACTION_HANGUP_FROM_NOTIFICATION -> {
                clearOngoingNotification()
                onHangupRequested?.invoke()
                stopSelf()
                return START_NOT_STICKY
            }

            ACTION_START_OR_UPDATE -> {
                callerName = intent.getStringExtra(EXTRA_CALLER_NAME)
                    ?.trim()
                    ?.ifEmpty { "In Love" }
                    ?: callerName
                statusText = intent.getStringExtra(EXTRA_STATUS_TEXT)
                    ?.trim()
                    ?.ifEmpty { "On call" }
                    ?: statusText
                isConnected = intent.getBooleanExtra(EXTRA_IS_CONNECTED, isConnected)
                val incomingStart = intent.getLongExtra(EXTRA_STARTED_AT_MS, 0L)
                if (incomingStart > 0L) {
                    startedAtMs = incomingStart
                } else if (startedAtMs == 0L) {
                    startedAtMs = System.currentTimeMillis()
                }

                val notification = buildCallNotification()
                if (!startForegroundSafely(notification)) {
                    // CallStyle notifications MUST be posted within startForeground() on Android 12+.
                    // Posting CallStyle via NotificationManager.notify() throws IllegalArgumentException.
                    // Fall back to a standard non-CallStyle notification if startForeground failed.
                    try {
                        val fallbackNotif = buildFallbackNotification()
                        (getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager)
                            ?.notify(NOTIFICATION_ID, fallbackNotif)
                    } catch (_: Exception) {
                    }
                    stopSelf()
                    return START_NOT_STICKY
                }
                return START_STICKY
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        clearOngoingNotification()
        super.onDestroy()
    }

    private fun startForegroundSafely(notification: Notification): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val hasRecordAudio = ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.RECORD_AUDIO,
                ) == PackageManager.PERMISSION_GRANTED

                val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    if (hasRecordAudio) {
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE or ServiceInfo.FOREGROUND_SERVICE_TYPE_PHONE_CALL
                    } else {
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_PHONE_CALL
                    }
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    if (hasRecordAudio) ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE else ServiceInfo.FOREGROUND_SERVICE_TYPE_PHONE_CALL
                } else {
                    0
                }

                if (type != 0) {
                    startForeground(NOTIFICATION_ID, notification, type)
                } else {
                    startForeground(NOTIFICATION_ID, notification)
                }
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun buildFallbackNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("expandCall", true)
        }
        val openPending = PendingIntent.getActivity(
            this,
            NOTIFICATION_ID,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_inlove)
            .setContentTitle(callerName)
            .setContentText(statusText)
            .setOngoing(true)
            .setContentIntent(openPending)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .build()
    }

    private fun clearOngoingNotification() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {
        }
        (getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager)
            ?.cancel(NOTIFICATION_ID)
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        // IMPORTANCE_DEFAULT (with sound/vibration disabled) is required so
        // Android 12+ and ColorOS Fluid Cloud elevate CallStyle into a top chip.
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Ongoing Calls",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "Displays an ongoing call status pill while minimizing a call"
            setSound(null, null)
            enableVibration(false)
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildCallNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("expandCall", true)
        }
        val openPending = PendingIntent.getActivity(
            this,
            NOTIFICATION_ID,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val hangupIntent = Intent(this, OngoingCallForegroundService::class.java).apply {
            action = ACTION_HANGUP_FROM_NOTIFICATION
        }
        val hangupPending = PendingIntent.getService(
            this,
            NOTIFICATION_ID + 1,
            hangupIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val whenMs = if (isConnected && startedAtMs > 0L) {
            startedAtMs
        } else {
            System.currentTimeMillis()
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val person = Person.Builder()
                .setName(callerName)
                .setImportant(true)
                .build()
            val callStyle = Notification.CallStyle.forOngoingCall(person, hangupPending)
            val builder = Notification.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_inlove)
                .setContentTitle(callerName)
                .setContentText(statusText)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setCategory(Notification.CATEGORY_CALL)
                .setStyle(callStyle)
                .setContentIntent(openPending)
                .setWhen(whenMs)
                .setShowWhen(true)
                .setUsesChronometer(isConnected)
                .setColor(0xFF1DB954.toInt())

            // Request promoted Live Update / status-bar capsule on Android 16+.
            try {
                builder.javaClass
                    .getMethod("setRequestPromotedOngoing", Boolean::class.javaPrimitiveType)
                    .invoke(builder, true)
            } catch (_: Exception) {
            }

            return builder.build()
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_inlove)
            .setContentTitle(callerName)
            .setContentText(statusText)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setContentIntent(openPending)
            .setWhen(whenMs)
            .setUsesChronometer(isConnected)
            .setColor(0xFF1DB954.toInt())
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Hang up",
                hangupPending,
            )
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .build()
    }
}
