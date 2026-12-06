package com.example.love_in_chat

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import kotlin.math.max

class LiveLocationForegroundService : Service() {

    companion object {
        const val ACTION_START = "com.example.love_in_chat.action.LIVE_LOC_START"
        const val ACTION_STOP = "com.example.love_in_chat.action.LIVE_LOC_STOP"
        const val ACTION_STOP_FROM_NOTIFICATION =
            "com.example.love_in_chat.action.LIVE_LOC_STOP_NOTIFY"
        const val ACTION_UPDATE_TOKEN = "com.example.love_in_chat.action.LIVE_LOC_TOKEN"

        const val EXTRA_REST_URL = "restUrl"
        const val EXTRA_ACCESS_TOKEN = "accessToken"
        const val EXTRA_CONVERSATION_ID = "conversationId"
        const val EXTRA_SESSION_ID = "sessionId"
        const val EXTRA_EXPIRES_AT_MS = "expiresAtMs"
        const val EXTRA_CHAT_TITLE = "chatTitle"

        private const val CHANNEL_ID = "live_location_sharing"
        private const val NOTIFICATION_ID = 49210
        private const val MIN_UPDATE_INTERVAL_MS = 6_000L
    }

    private val networkExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var locationManager: LocationManager? = null
    private var restUrl: String = ""
    private var accessToken: String = ""
    private var conversationId: String = ""
    private var sessionId: String = ""
    private var expiresAtMs: Long = 0L
    private var chatTitle: String = "Chat"
    private var lastSentAtMs: Long = 0L

    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            handleNewLocation(location)
        }

        @Deprecated("Deprecated in Java")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {}
    }

    private val tickerRunnable = object : Runnable {
        override fun run() {
            if (expiresAtMs > 0L && System.currentTimeMillis() >= expiresAtMs) {
                stopTrackingAndService(notifyServer = false)
                return
            }
            updateNotification()
            mainHandler.postDelayed(this, 30_000L)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        locationManager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopTrackingAndService(notifyServer = false)
                return START_NOT_STICKY
            }

            ACTION_STOP_FROM_NOTIFICATION -> {
                stopTrackingAndService(notifyServer = true)
                return START_NOT_STICKY
            }

            ACTION_UPDATE_TOKEN -> {
                val updated = intent.getStringExtra(EXTRA_ACCESS_TOKEN)
                if (!updated.isNullOrBlank()) {
                    accessToken = updated
                }
                return START_STICKY
            }

            ACTION_START -> {
                restUrl = intent.getStringExtra(EXTRA_REST_URL)?.trimEnd('/') ?: ""
                accessToken = intent.getStringExtra(EXTRA_ACCESS_TOKEN) ?: ""
                conversationId = intent.getStringExtra(EXTRA_CONVERSATION_ID) ?: ""
                sessionId = intent.getStringExtra(EXTRA_SESSION_ID) ?: ""
                expiresAtMs = intent.getLongExtra(EXTRA_EXPIRES_AT_MS, 0L)
                chatTitle = intent.getStringExtra(EXTRA_CHAT_TITLE) ?: "Chat"

                if (restUrl.isBlank() ||
                    accessToken.isBlank() ||
                    conversationId.isBlank() ||
                    sessionId.isBlank()
                ) {
                    stopSelf()
                    return START_NOT_STICKY
                }

                startAsForeground(buildNotification())
                startLocationUpdates()
                mainHandler.removeCallbacks(tickerRunnable)
                mainHandler.postDelayed(tickerRunnable, 30_000L)
                return START_STICKY
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(tickerRunnable)
        stopLocationUpdates()
        networkExecutor.shutdown()
        super.onDestroy()
    }

    private fun startAsForeground(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun hasLocationPermission(): Boolean {
        val fine = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    private fun startLocationUpdates() {
        stopLocationUpdates()
        if (!hasLocationPermission()) {
            stopTrackingAndService(notifyServer = false)
            return
        }
        val lm = locationManager ?: return
        try {
            if (lm.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                lm.requestLocationUpdates(
                    LocationManager.GPS_PROVIDER,
                    10_000L,
                    10f,
                    locationListener,
                    Looper.getMainLooper(),
                )
            }
            if (lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                lm.requestLocationUpdates(
                    LocationManager.NETWORK_PROVIDER,
                    15_000L,
                    15f,
                    locationListener,
                    Looper.getMainLooper(),
                )
            }
        } catch (_: SecurityException) {
            stopTrackingAndService(notifyServer = false)
        } catch (_: Exception) {
        }
    }

    private fun stopLocationUpdates() {
        try {
            locationManager?.removeUpdates(locationListener)
        } catch (_: Exception) {
        }
    }

    private fun handleNewLocation(location: Location) {
        val now = System.currentTimeMillis()
        if (expiresAtMs > 0L && now >= expiresAtMs) {
            stopTrackingAndService(notifyServer = false)
            return
        }
        if (now - lastSentAtMs < MIN_UPDATE_INTERVAL_MS) return
        lastSentAtMs = now

        val payload = JSONObject().apply {
            put("latitude", location.latitude)
            put("longitude", location.longitude)
            if (location.hasBearing()) put("heading", location.bearing.toDouble())
            if (location.hasSpeed()) put("speed", location.speed.toDouble())
        }.toString()

        val targetUrl = "$restUrl/api/conversations/$conversationId/live-locations/$sessionId"
        val tokenSnapshot = accessToken

        networkExecutor.execute {
            var conn: HttpURLConnection? = null
            try {
                conn = (URL(targetUrl).openConnection() as HttpURLConnection).apply {
                    requestMethod = "PATCH"
                    connectTimeout = 10_000
                    readTimeout = 10_000
                    doOutput = true
                    setRequestProperty("Authorization", "Bearer $tokenSnapshot")
                    setRequestProperty("Content-Type", "application/json")
                }
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                    writer.write(payload)
                }
                val code = conn.responseCode
                if (code == 404 || code == 409 || code == 410) {
                    mainHandler.post { stopTrackingAndService(notifyServer = false) }
                }
            } catch (_: Exception) {
            } finally {
                conn?.disconnect()
            }
        }
    }

    private fun stopTrackingAndService(notifyServer: Boolean) {
        mainHandler.removeCallbacks(tickerRunnable)
        stopLocationUpdates()

        fun finishStop() {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
            stopSelf()
        }

        if (notifyServer && restUrl.isNotBlank() && accessToken.isNotBlank()) {
            val stopUrl =
                "$restUrl/api/conversations/$conversationId/live-locations/$sessionId/stop"
            val tokenSnapshot = accessToken
            networkExecutor.execute {
                var conn: HttpURLConnection? = null
                try {
                    conn = (URL(stopUrl).openConnection() as HttpURLConnection).apply {
                        requestMethod = "POST"
                        connectTimeout = 8_000
                        readTimeout = 8_000
                        doOutput = true
                        setRequestProperty("Authorization", "Bearer $tokenSnapshot")
                    }
                    conn.responseCode
                } catch (_: Exception) {
                } finally {
                    conn?.disconnect()
                    mainHandler.post { finishStop() }
                }
            }
            return
        }

        finishStop()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Live Location Sharing",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Keeps your live location updated while sharing in chat"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun updateNotification() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        manager.notify(NOTIFICATION_ID, buildNotification())
    }

    private fun buildNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val stopIntent = Intent(this, LiveLocationForegroundService::class.java).apply {
            action = ACTION_STOP_FROM_NOTIFICATION
        }
        val stopPending = PendingIntent.getService(
            this,
            1,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val remainingMins = if (expiresAtMs > 0L) {
            max(1L, (expiresAtMs - System.currentTimeMillis() + 59_999L) / 60_000L)
        } else {
            0L
        }
        val contentText = if (remainingMins > 0L) {
            "$chatTitle • ${remainingMins}m remaining"
        } else {
            "Sharing with $chatTitle"
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Sharing live location")
            .setContentText(contentText)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openPending)
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Stop",
                stopPending,
            )
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }
}
