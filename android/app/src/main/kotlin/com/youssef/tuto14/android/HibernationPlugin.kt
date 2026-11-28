package com.youssef.tuto14.android

import android.Manifest
import android.app.ActivityManager
import android.app.AppOpsManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Process
import android.provider.Settings
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Pont de l'écran Hibernation. Analyse asynchrone, métadonnées légères
 * (jamais d'icônes), état réel des autorisations et file d'arrêt via le
 * service d'accessibilité. Aucun root, aucun réseau, aucune télémétrie.
 */
class HibernationPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    companion object {
        private const val CHANNEL = "com.youssef.tuto14/hibernation"
        private const val PROGRESS_CHANNEL = "com.youssef.tuto14/force-stop-progress"
    }

    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private var progressChannel: EventChannel? = null
    private var progressSink: EventChannel.EventSink? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler(this)
        progressChannel = EventChannel(binding.binaryMessenger, PROGRESS_CHANNEL)
        progressChannel?.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                progressSink = events
            }

            override fun onCancel(arguments: Any?) {
                progressSink = null
            }
        })
        GoldenCleanAccessibilityService.onProgress = { event ->
            try {
                progressSink?.success(event)
            } catch (_: Exception) {
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        progressChannel?.setStreamHandler(null)
        progressChannel = null
        progressSink = null
        GoldenCleanAccessibilityService.onProgress = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getBackgroundApps" -> analyzeApps(result)
            "getMemoryInfo" -> safe(result, "getMemoryInfo") { AppAnalyzerEngine.memoryInfo(context) }
            "hasUsageAccess" -> safe(result, "hasUsageAccess") { hasUsageAccess() }
            "killBackgroundProcesses" -> safe(result, "killBackgroundProcesses") {
                kill(call.argument<String>("packageName") ?: "")
            }
            "openAppSettings" -> safe(result, "openAppSettings") {
                openAppSettings(call.argument<String>("packageName") ?: "")
            }
            "openUsageAccessSettings" -> safe(result, "openUsageAccessSettings") {
                startSettings(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
            }
            "isAccessibilityGranted" -> safe(result, "isAccessibilityGranted") {
                GoldenCleanAccessibilityService.isGranted(context)
            }
            "openAccessibilitySettings" -> safe(result, "openAccessibilitySettings") {
                startSettings(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
            }
            // Tente d'ouvrir la fiche du service ; Android peut ignorer ces
            // extras et afficher seulement la liste : l'utilisateur est
            // alors invité à chercher le service manuellement.
            "openAccessibilityServiceSettings" -> safe(result, "openAccessibilityServiceSettings") {
                val component = ComponentName(
                    context,
                    GoldenCleanAccessibilityService::class.java,
                ).flattenToString()
                val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                intent.putExtra(":settings:fragment_args_key", component)
                intent.putExtra("android.intent.extra.COMPONENT_NAME", component)
                startSettings(intent)
            }
            "forceStopPackages" -> safe(result, "forceStopPackages") {
                forceStop(call.argument<List<String>>("packages") ?: emptyList())
            }
            "cancelForceStop" -> safe(result, "cancelForceStop") {
                GoldenCleanAccessibilityService.cancelCurrent()
                true
            }
            "getAutoConfig" -> safe(result, "getAutoConfig") { autoConfig() }
            "setAutoHibernate" -> safe(result, "setAutoHibernate") {
                prefs().edit().putBoolean(
                    GoldenCleanAccessibilityService.KEY_AUTO,
                    call.argument<Boolean>("enabled") == true,
                ).apply()
                true
            }
            "setSelectedPackages" -> safe(result, "setSelectedPackages") {
                prefs().edit().putStringSet(
                    GoldenCleanAccessibilityService.KEY_SELECTED,
                    (call.argument<List<String>>("packages") ?: emptyList()).toSet(),
                ).apply()
                true
            }
            "setIgnoredPackages" -> safe(result, "setIgnoredPackages") {
                prefs().edit().putStringSet(
                    GoldenCleanAccessibilityService.KEY_IGNORED,
                    (call.argument<List<String>>("packages") ?: emptyList()).toSet(),
                ).apply()
                true
            }
            "takeOpenRequest" -> safe(result, "takeOpenRequest") {
                val pending = prefs().getBoolean(GoldenCleanAccessibilityService.KEY_OPEN_REQUEST, false)
                if (pending) {
                    prefs().edit().putBoolean(GoldenCleanAccessibilityService.KEY_OPEN_REQUEST, false).apply()
                }
                pending
            }
            "canDrawOverlays" -> safe(result, "canDrawOverlays") { Settings.canDrawOverlays(context) }
            "openOverlaySettings" -> safe(result, "openOverlaySettings") {
                startSettings(
                    Intent(
                        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        Uri.parse("package:${context.packageName}"),
                    ),
                )
            }
            "canTurnScreenOff" -> safe(result, "canTurnScreenOff") {
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.WRITE_SECURE_SETTINGS,
                ) == PackageManager.PERMISSION_GRANTED
            }
            else -> result.notImplemented()
        }
    }

    private fun prefs() = context.getSharedPreferences(
        GoldenCleanAccessibilityService.PREFS,
        Context.MODE_PRIVATE,
    )

    private fun safe(result: MethodChannel.Result, method: String, block: () -> Any?) {
        try {
            result.success(block())
        } catch (e: SecurityException) {
            result.error("PERMISSION_DENIED", e.message ?: "Accès refusé pendant $method.", null)
        } catch (e: Exception) {
            result.error("OPERATION_FAILED", e.message ?: "Échec de $method.", null)
        }
    }

    /** Analyse asynchrone hors UI thread, puis une seule réponse légère. */
    private fun analyzeApps(result: MethodChannel.Result) {
        AppAnalyzerEngine.analyze(context) { items ->
            try {
                result.success(mapOf("items" to items))
            } catch (e: Exception) {
                result.error("ANALYZE_FAILED", e.message ?: "Analyse impossible.", null)
            }
        }
    }

    private fun autoConfig(): Map<String, Any?> {
        val p = prefs()
        return mapOf(
            "accessibilityGranted" to GoldenCleanAccessibilityService.isGranted(context),
            "overlayGranted" to Settings.canDrawOverlays(context),
            "auto" to p.getBoolean(GoldenCleanAccessibilityService.KEY_AUTO, false),
            "running" to p.getBoolean(GoldenCleanAccessibilityService.KEY_RUNNING, false),
            "canTurnScreenOff" to (ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.WRITE_SECURE_SETTINGS,
            ) == PackageManager.PERMISSION_GRANTED),
            "adbMode" to AppSafety.hasSecureSettings(context),
            "selected" to (p.getStringSet(GoldenCleanAccessibilityService.KEY_SELECTED, emptySet()) ?: emptySet()).toList(),
            "ignored" to (p.getStringSet(GoldenCleanAccessibilityService.KEY_IGNORED, emptySet()) ?: emptySet()).toList(),
            "journal" to (p.getString("journal", "") ?: ""),
        )
    }

    private fun hasUsageAccess(): Boolean {
        val ops = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ops.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                context.packageName,
            )
        } else {
            @Suppress("DEPRECATION")
            ops.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                context.packageName,
            )
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    /** Repli best-effort quand le service d'accessibilité est indisponible. */
    private fun kill(packageName: String): Map<String, Any?> {
        if (AppSafety.isCritical(context, packageName)) {
            return mapOf("ok" to false, "error" to "Application protégée : aucune action.")
        }
        if (AppSafety.isAlreadyStopped(context, packageName)) {
            return mapOf("ok" to false, "error" to "Déjà arrêtée : aucune action.")
        }
        return try {
            val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            am.killBackgroundProcesses(packageName)
            mapOf(
                "ok" to true,
                "error" to "Demande envoyée à Android. Sans root, l'arrêt effectif n'est pas garanti.",
            )
        } catch (e: SecurityException) {
            mapOf("ok" to false, "error" to "Android a refusé l'arrêt (permission insuffisante).")
        } catch (e: Exception) {
            mapOf("ok" to false, "error" to (e.message ?: "Arrêt impossible."))
        }
    }

    private fun forceStop(packages: List<String>): List<Map<String, Any?>> {
        if (!GoldenCleanAccessibilityService.isGranted(context)) {
            return listOf(
                mapOf(
                    "packageName" to "",
                    "status" to "bloqué",
                    "message" to "Service d'accessibilité non activé.",
                ),
            )
        }
        // Double garde-fou côté natif : même si une sélection corrompue ou
        // obsolète arrive du Dart, rien n'est tenté sur une application
        // protégée, ignorée ou déjà arrêtée.
        val prefs = context.getSharedPreferences(
            GoldenCleanAccessibilityService.PREFS,
            Context.MODE_PRIVATE,
        )
        val ignored = prefs.getStringSet(
            GoldenCleanAccessibilityService.KEY_IGNORED,
            emptySet(),
        ) ?: emptySet()
        val targets = packages.distinct().filter { pkg ->
            pkg.isNotBlank() &&
                !ignored.contains(pkg) &&
                !AppSafety.isProtected(context, pkg) &&
                !AppSafety.isAlreadyStopped(context, pkg)
        }
        if (targets.isEmpty()) {
            return listOf(
                mapOf(
                    "packageName" to "",
                    "status" to "ignoré",
                    "message" to "Aucune application éligible : exclusions et liste Ignorer appliquées.",
                ),
            )
        }
        val latch = CountDownLatch(1)
        var results: List<Map<String, Any?>> = emptyList()
        GoldenCleanAccessibilityService.forceStop(targets) { value ->
            results = value
            latch.countDown()
        }
        return if (latch.await(120, TimeUnit.SECONDS)) {
            results
        } else {
            GoldenCleanAccessibilityService.cancelCurrent()
            listOf(
                mapOf(
                    "packageName" to "",
                    "status" to "timeout",
                    "message" to "Délai global dépassé : opération annulée.",
                ),
            )
        }
    }

    private fun startSettings(intent: Intent): Boolean = try {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
        true
    } catch (e: Exception) {
        false
    }

    private fun openAppSettings(packageName: String): Boolean {
        if (AppSafety.isProtected(context, packageName)) return false
        return startSettings(
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:$packageName"),
            ),
        )
    }
}
