package com.youssef.tuto14.android

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Sélecteur de fichier JSON pour l'import des réglages.
 *
 * Canal dédié : le plugin des stats conserve seul le canal
 * "com.youssef.tuto14/stats", aucun gestionnaire n'est écrasé.
 * Aucun fichier n'est modifié ici : le contenu choisi est simplement renvoyé
 * à Dart, qui le valide puis demande confirmation avant toute écriture.
 */
class SettingsPickerPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {

    companion object {
        private const val CHANNEL = "com.youssef.tuto14/settings"
        private const val REQUEST_PICK_SETTINGS = 3101
    }

    private var channel: MethodChannel? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pending: MethodChannel.Result? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel?.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        onDetachedFromActivity()
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        pending?.error("CANCELLED", "Import interrompu.", null)
        pending = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "pickSettingsJson") {
            pickSettingsJson(result)
        } else {
            result.notImplemented()
        }
    }

    @Suppress("DEPRECATION")
    private fun pickSettingsJson(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("BUSY", "Un import est deja en cours.", null)
            return
        }
        val activity = activityBinding?.activity
        if (activity == null) {
            result.error("NO_ACTIVITY", "Selecteur de fichiers indisponible.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            type = "*/*"
            addCategory(Intent.CATEGORY_OPENABLE)
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain"))
        }
        pending = result
        try {
            activity.startActivityForResult(intent, REQUEST_PICK_SETTINGS)
        } catch (e: Exception) {
            pending = null
            result.error("PICK_FAILED", e.message ?: "Selecteur de fichiers indisponible.", null)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK_SETTINGS) return false
        val pendingResult = pending ?: return true
        pending = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            pendingResult.success(null)
            return true
        }
        val uri: Uri = data.data ?: run {
            pendingResult.success(null)
            return true
        }
        try {
            val text = activityBinding?.activity?.contentResolver?.openInputStream(uri)?.use { input ->
                input.bufferedReader(Charsets.UTF_8).use { it.readText() }
            }
            if (text == null) {
                pendingResult.error("READ_FAILED", "Impossible de lire le fichier choisi.", null)
            } else {
                pendingResult.success(text)
            }
        } catch (e: Exception) {
            pendingResult.error("READ_FAILED", e.message ?: "Lecture du fichier impossible.", null)
        }
        return true
    }
}
