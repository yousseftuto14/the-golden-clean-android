package com.youssef.tuto14.android

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Lecture des états d'autorisation réels et ouverture des réglages système.
 *
 * Canal dédié : aucun canal existant (stats / settings / lansync) n'est
 * modifié ou écrasé. Ce plugin ne demande jamais d'autorisation : il lit
 * l'état données par Android et ouvre uniquement des écrans de réglages sur
 * action explicite de l'utilisateur.
 */
class PermissionPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    companion object {
        private const val CHANNEL = "com.youssef.tuto14/permissions"
        private const val GRANTED = "granted"
        private const val DENIED = "denied"
        private const val NOT_APPLICABLE = "not_applicable"
    }

    private lateinit var channel: MethodChannel
    private lateinit var context: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPermissionStatuses" -> result.success(statuses())
            "openPermissionSettings" -> result.success(
                openSettings(call.argument<String>("kind"))
            )
            else -> result.notImplemented()
        }
    }

    private fun state(granted: Boolean): String = if (granted) GRANTED else DENIED

    private fun statuses(): Map<String, Any> {
        val notifications = if (Build.VERSION.SDK_INT >= 33) {
            state(
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS,
                ) == PackageManager.PERMISSION_GRANTED
            )
        } else {
            NOT_APPLICABLE
        }

        val manageExternalStorage = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            state(Environment.isExternalStorageManager())
        } else {
            NOT_APPLICABLE
        }

        val writeExternalStorage = if (Build.VERSION.SDK_INT <= 29) {
            @Suppress("DEPRECATION")
            state(
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.WRITE_EXTERNAL_STORAGE,
                ) == PackageManager.PERMISSION_GRANTED
            )
        } else {
            NOT_APPLICABLE
        }

        val installUnknownApps = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            state(context.packageManager.canRequestPackageInstalls())
        } else {
            NOT_APPLICABLE
        }

        return mapOf(
            "sdk" to Build.VERSION.SDK_INT,
            "notifications" to notifications,
            "manageExternalStorage" to manageExternalStorage,
            "writeExternalStorage" to writeExternalStorage,
            "installUnknownApps" to installUnknownApps,
        )
    }

    private fun openSettings(kind: String?): Boolean {
        if (kind == null || kind == "legacy_storage") return false
        val packageUri = Uri.parse("package:${context.packageName}")
        val intent = when (kind) {
            "all_files" -> Intent(
                Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                packageUri,
            )
            "notifications" -> Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                .putExtra("android.provider.extra.APP_PACKAGE", context.packageName)
            "install_unknown" -> Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                packageUri,
            )
            else -> return false
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            context.startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }
}
