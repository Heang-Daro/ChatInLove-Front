package com.example.love_in_chat

import android.app.PictureInPictureParams
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val PIP_CHANNEL = "com.example.love_in_chat/pip"
    }

    private var isCallActiveForPip = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PIP_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enableCallPip" -> {
                        isCallActiveForPip = true
                        val numerator = call.argument<Int>("numerator") ?: 3
                        val denominator = call.argument<Int>("denominator") ?: 4
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && hasPipFeature()) {
                            val params = PictureInPictureParams.Builder()
                                .setAspectRatio(Rational(numerator, denominator))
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
                        val numerator = call.argument<Int>("numerator") ?: 3
                        val denominator = call.argument<Int>("denominator") ?: 4
                        val builder = PictureInPictureParams.Builder()
                            .setAspectRatio(Rational(numerator, denominator))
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
}
