package com.example.love_in_chat

import android.content.ComponentName
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.telecom.CallAudioState
import android.telecom.Connection
import android.telecom.ConnectionRequest
import android.telecom.ConnectionService
import android.telecom.DisconnectCause
import android.telecom.PhoneAccount
import android.telecom.PhoneAccountHandle
import android.telecom.TelecomManager
import android.util.Log
import java.util.concurrent.ConcurrentHashMap

/**
 * Self-managed [ConnectionService] for integrating active VoIP calls with
 * Android Telecom (`MANAGE_OWN_CALLS`). Falls back cleanly if the OEM blocks
 * self-managed PhoneAccounts or Telecom calls fail.
 */
class CallConnectionService : ConnectionService() {

    companion object {
        private const val TAG = "CallConnectionService"
        private const val PHONE_ACCOUNT_ID = "love_in_chat_self_managed_calls"

        private val activeConnections = ConcurrentHashMap<String, VoipConnection>()

        @Volatile
        var onMuteStateChanged: ((Boolean) -> Unit)? = null

        @Volatile
        var onHangupRequested: (() -> Unit)? = null

        fun getPhoneAccountHandle(context: Context): PhoneAccountHandle {
            return PhoneAccountHandle(
                ComponentName(context.applicationContext, CallConnectionService::class.java),
                PHONE_ACCOUNT_ID,
            )
        }

        fun ensurePhoneAccountRegistered(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
            return try {
                val telecom = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                    ?: return false
                val handle = getPhoneAccountHandle(context)
                val builder = PhoneAccount.builder(handle, "In Love")
                    .setCapabilities(PhoneAccount.CAPABILITY_SELF_MANAGED)
                    .addSupportedUriScheme(PhoneAccount.SCHEME_SIP)
                    .addSupportedUriScheme(PhoneAccount.SCHEME_TEL)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    val extras = Bundle().apply {
                        putBoolean(PhoneAccount.EXTRA_LOG_SELF_MANAGED_CALLS, false)
                    }
                    builder.setExtras(extras)
                }
                telecom.registerPhoneAccount(builder.build())
                true
            } catch (t: Throwable) {
                Log.w(TAG, "Self-managed PhoneAccount registration skipped: ${t.message}")
                false
            }
        }

        fun startOrUpdateCall(
            context: Context,
            callId: String,
            callerName: String,
            isVideo: Boolean,
            connected: Boolean,
        ) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            try {
                if (!ensurePhoneAccountRegistered(context)) return
                val existing = activeConnections[callId]
                if (existing != null) {
                    existing.updateMetadata(callerName, isVideo, connected)
                    return
                }
                val telecom = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                    ?: return
                val handle = getPhoneAccountHandle(context)
                val extras = Bundle().apply {
                    putString("callId", callId)
                    putString("callerName", callerName)
                    putBoolean("isVideo", isVideo)
                    putBoolean("connected", connected)
                    putParcelable(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, handle)
                }
                val address = Uri.fromParts(PhoneAccount.SCHEME_SIP, callId, null)
                if (connected) {
                    telecom.addNewIncomingCall(handle, extras)
                } else {
                    val outgoingExtras = Bundle().apply {
                        putParcelable(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, handle)
                        putBundle(TelecomManager.EXTRA_OUTGOING_CALL_EXTRAS, extras)
                    }
                    telecom.placeCall(address, outgoingExtras)
                }
            } catch (t: Throwable) {
                Log.w(TAG, "Telecom call start fell back cleanly: ${t.message}")
            }
        }

        fun setCallConnected(callId: String) {
            val conn = activeConnections[callId] ?: return
            if (conn.state != Connection.STATE_ACTIVE) {
                conn.setActive()
            }
        }

        fun setCallMuted(callId: String?, muted: Boolean) {
            val targets = if (callId != null) {
                listOfNotNull(activeConnections[callId])
            } else {
                activeConnections.values.toList()
            }
            for (conn in targets) {
                conn.applyAppMute(muted)
            }
        }

        fun endCall(callId: String?) {
            if (callId != null) {
                activeConnections.remove(callId)?.endFromApp()
            } else {
                val keys = activeConnections.keys.toList()
                for (key in keys) {
                    activeConnections.remove(key)?.endFromApp()
                }
            }
        }
    }

    override fun onCreateIncomingConnection(
        connectionManagerPhoneAccount: PhoneAccountHandle?,
        request: ConnectionRequest?,
    ): Connection {
        return createConnection(request, incoming = true)
    }

    override fun onCreateOutgoingConnection(
        connectionManagerPhoneAccount: PhoneAccountHandle?,
        request: ConnectionRequest?,
    ): Connection {
        return createConnection(request, incoming = false)
    }

    private fun createConnection(request: ConnectionRequest?, incoming: Boolean): VoipConnection {
        val extras = request?.extras ?: Bundle()
        val callId = extras.getString("callId") ?: System.currentTimeMillis().toString()
        val callerName = extras.getString("callerName") ?: "In Love"
        val isVideo = extras.getBoolean("isVideo", false)
        val connected = extras.getBoolean("connected", false)

        val connection = VoipConnection(callId).apply {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N_MR1) {
                connectionProperties = Connection.PROPERTY_SELF_MANAGED
            }
            connectionCapabilities = Connection.CAPABILITY_MUTE or Connection.CAPABILITY_HOLD
            audioModeIsVoip = true
            setAddress(
                request?.address ?: Uri.fromParts(PhoneAccount.SCHEME_SIP, callId, null),
                TelecomManager.PRESENTATION_ALLOWED,
            )
            setCallerDisplayName(callerName, TelecomManager.PRESENTATION_ALLOWED)
            if (isVideo) {
                setVideoState(android.telecom.VideoProfile.STATE_BIDIRECTIONAL)
            }
            if (connected) {
                setActive()
            } else if (incoming) {
                setRinging()
            } else {
                setDialing()
            }
        }
        activeConnections[callId] = connection
        return connection
    }

    private class VoipConnection(private val callId: String) : Connection() {
        private var lastAppMuted = false

        fun updateMetadata(callerName: String, isVideo: Boolean, connected: Boolean) {
            setCallerDisplayName(callerName, TelecomManager.PRESENTATION_ALLOWED)
            if (isVideo) {
                setVideoState(android.telecom.VideoProfile.STATE_BIDIRECTIONAL)
            } else {
                setVideoState(android.telecom.VideoProfile.STATE_AUDIO_ONLY)
            }
            if (connected && state != STATE_ACTIVE) {
                setActive()
            }
        }

        fun applyAppMute(muted: Boolean) {
            lastAppMuted = muted
        }

        fun endFromApp() {
            activeConnections.remove(callId)
            setDisconnected(DisconnectCause(DisconnectCause.LOCAL))
            destroy()
        }

        override fun onCallAudioStateChanged(state: CallAudioState?) {
            val systemMuted = state?.isMuted ?: return
            if (systemMuted != lastAppMuted) {
                lastAppMuted = systemMuted
                onMuteStateChanged?.invoke(systemMuted)
            }
        }

        override fun onDisconnect() {
            activeConnections.remove(callId)
            setDisconnected(DisconnectCause(DisconnectCause.LOCAL))
            destroy()
            onHangupRequested?.invoke()
        }

        override fun onAbort() {
            activeConnections.remove(callId)
            setDisconnected(DisconnectCause(DisconnectCause.CANCELED))
            destroy()
            onHangupRequested?.invoke()
        }

        override fun onHold() {
            setOnHold()
        }

        override fun onUnhold() {
            setActive()
        }
    }
}
