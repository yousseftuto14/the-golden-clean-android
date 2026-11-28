package com.youssef.tuto14.android

import android.app.Activity
import android.content.Intent
import android.speech.RecognizerIntent
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Commandes vocales ponctuelles via RecognizerIntent.ACTION_RECOGNIZE_SPEECH.
 *
 * Ce plugin n'enregistre aucun audio, n'ouvre aucun microphone en continu et
 * n'envoie rien à un serveur applicatif : Android affiche son propre écran de
 * saisie vocale et seul le texte reconnu est renvoyé à Dart. Aucune permission
 * microphone supplémentaire n'est demandée par The Golden Clean.
 *
 * Canal dédié : aucun canal existant n'est modifié ni écrasé.
 */
class VoiceCommandPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {

    companion object {
        private const val CHANNEL = "com.youssef.tuto14/voice"
        private const val REQUEST_VOICE = 3201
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
        pending?.error("CANCELLED", "Écoute interrompue.", null)
        pending = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "listen") {
            listen(result)
        } else {
            result.notImplemented()
        }
    }

    @Suppress("DEPRECATION")
    private fun listen(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("BUSY", "Une écoute est déjà en cours.", null)
            return
        }
        val activity = activityBinding?.activity
        if (activity == null) {
            result.error("NO_ACTIVITY", "Écoute vocale indisponible ici.", null)
            return
        }
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
            )
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "fr-FR")
            putExtra(RecognizerIntent.EXTRA_PROMPT, "Dicte une commande")
        }
        if (intent.resolveActivity(activity.packageManager) == null) {
            result.error(
                "NO_VOICE_SERVICE",
                "Aucun service vocal Android n'est disponible sur cet appareil.",
                null,
            )
            return
        }
        pending = result
        try {
            activity.startActivityForResult(intent, REQUEST_VOICE)
        } catch (e: Exception) {
            pending = null
            result.error(
                "VOICE_FAILED",
                e.message ?: "Impossible d'ouvrir la saisie vocale.",
                null,
            )
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_VOICE) return false
        val pendingResult = pending ?: return true
        pending = null
        if (resultCode != Activity.RESULT_OK) {
            pendingResult.error("CANCELLED", "Écoute annulée : aucune action effectuée.", null)
            return true
        }
        val spoken = data
            ?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
            ?.firstOrNull { it.isNotBlank() }
            ?.trim()
        if (spoken.isNullOrEmpty()) {
            pendingResult.error("NO_SPEECH", "Aucune parole reconnue : aucune action effectuée.", null)
        } else {
            pendingResult.success(mapOf("text" to spoken))
        }
        return true
    }
}
