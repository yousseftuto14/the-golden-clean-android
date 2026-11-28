package com.youssef.tuto14.android

import android.accessibilityservice.AccessibilityService
import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.util.Date
import java.util.Locale

/**
 * Service d'accessibilité original : il ouvre la fiche système d'une
 * application, repère le bouton « Forcer l'arrêt » puis confirme le dialogue.
 * Rien n'est simulé hors de l'interface système, aucun root, aucune donnée
 * envoyée sur le réseau. Chaque résultat est horodaté et vérifié.
 */
class GoldenCleanAccessibilityService : AccessibilityService() {
    companion object {
        const val PREFS = "hibernation_prefs"
        const val KEY_AUTO = "auto_hibernate_screen_off"
        const val KEY_SELECTED = "selected_packages"
        const val KEY_IGNORED = "ignored_packages"
        const val KEY_RUNNING = "auto_running"
        const val KEY_OPEN_REQUEST = "open_request"

        var instance: GoldenCleanAccessibilityService? = null
        var onProgress: ((Map<String, Any?>) -> Unit)? = null
        private var machine: HibernationStateMachine? = null

        fun isGranted(context: Context): Boolean {
            val enabled = Settings.Secure.getString(
                context.contentResolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
            ) ?: return false
            val component = ComponentName(context, GoldenCleanAccessibilityService::class.java)
                .flattenToString()
            return enabled.split(':').any { it.equals(component, ignoreCase = true) }
        }

        /** Lance une file séquentielle. Le callback reçoit un résultat par paquet. */
        fun forceStop(packages: List<String>, callback: (List<Map<String, Any?>>) -> Unit) {
            val service = instance
            if (service == null || !isGranted(service)) {
                callback(
                    listOf(
                        mapOf(
                            "packageName" to "",
                            "status" to "bloqué",
                            "message" to "Service d'accessibilité non actif.",
                        )
                    )
                )
                return
            }
            Handler(Looper.getMainLooper()).post {
                if (machine != null) {
                    callback(
                        listOf(
                            mapOf(
                                "packageName" to "",
                                "status" to "bloqué",
                                "message" to "Une opération est déjà en cours.",
                            )
                        )
                    )
                    return@post
                }
                machine = HibernationStateMachine(
                    service,
                    { event ->
                        onProgress?.invoke(event)
                        service.appendJournal(event)
                    },
                    { results ->
                        service.appendJournal(mapOf("state" to "RESULTATS", "results" to results.size))
                        machine = null
                        callback(results)
                    },
                )
                machine?.start(packages)
            }
        }

        fun cancelCurrent() = machine?.cancel()
    }

    private val handler = Handler(Looper.getMainLooper())
    private var overlay: View? = null
    private val screenOffReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != Intent.ACTION_SCREEN_OFF) return
            val prefs = getSharedPreferences(PREFS, MODE_PRIVATE)
            if (!prefs.getBoolean(KEY_AUTO, false)) return
            val selected = prefs.getStringSet(KEY_SELECTED, emptySet())?.toList() ?: emptyList()
            val ignored = prefs.getStringSet(KEY_IGNORED, emptySet()) ?: emptySet()
            val targets = selected.filter { !ignored.contains(it) }
            if (targets.isEmpty() || !isGranted(context)) return
            prefs.edit().putBoolean(KEY_RUNNING, true).apply()
            appendJournal(mapOf("state" to "ECRAN_ETEINT", "count" to targets.size))
            forceStop(targets) {
                prefs.edit().putBoolean(KEY_RUNNING, false).apply()
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
        try {
            registerReceiver(screenOffReceiver, IntentFilter(Intent.ACTION_SCREEN_OFF))
        } catch (e: Exception) {
            // En cas d'échec, l'action manuelle reste disponible.
        }
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(screenOffReceiver)
        } catch (_: Exception) {
        }
        cancelCurrent()
        hideOverlay()
        instance = null
        super.onDestroy()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        machine?.onAccessibilityEvent(event)
    }

    override fun onInterrupt() {
        cancelCurrent()
    }

    /** Vérification réelle après le clic de confirmation. */
    fun isPackageRunning(packageName: String): Boolean = try {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
        (am.runningAppProcesses ?: emptyList()).any { proc ->
            (proc.pkgList?.contains(packageName) == true) ||
                proc.processName.substringBefore(':') == packageName
        }
    } catch (e: Exception) {
        // On ne prétend pas savoir : la vérification échoue prudemment.
        true
    }

    fun appendJournal(event: Map<String, Any?>) {
        try {
            val prefs = getSharedPreferences(PREFS, MODE_PRIVATE)
            val line = "${event["at"] ?: java.text.SimpleDateFormat("dd/MM HH:mm:ss", Locale.getDefault()).format(Date())}" +
                " · ${event["state"] ?: ""}" +
                " · ${event["packageName"] ?: ""}" +
                " · ${event["status"] ?: ""}" +
                " · ${event["message"] ?: ""}"
            val current = prefs.getString("journal", "") ?: ""
            val next = (line + "\n" + current).lineSequence().take(60).joinToString("\n")
            prefs.edit().putString("journal", next).apply()
        } catch (_: Exception) {
        }
    }

    /** Overlay discret, affiché uniquement pendant une opération, avec Annuler. */
    @SuppressLint("InflateParams")
    fun showOverlay() {
        if (overlay != null) return
        if (!Settings.canDrawOverlays(this)) return
        handler.post {
            try {
                val layout = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
                val label = TextView(this).apply {
                    text = "Hibernation en cours…"
                    setTextColor(Color.WHITE)
                    setPadding(24, 12, 24, 8)
                }
                val cancel = Button(this).apply {
                    text = "ANNULER"
                    setBackgroundColor(Color.DKGRAY)
                    setTextColor(Color.WHITE)
                    setOnClickListener { cancelCurrent() }
                }
                layout.addView(label)
                layout.addView(cancel)
                val type = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                    WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                } else {
                    @Suppress("DEPRECATION")
                    WindowManager.LayoutParams.TYPE_PHONE
                }
                val params = WindowManager.LayoutParams(
                    WindowManager.LayoutParams.WRAP_CONTENT,
                    WindowManager.LayoutParams.WRAP_CONTENT,
                    type,
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
                    PixelFormat.TRANSLUCENT,
                )
                params.gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
                val wm = getSystemService(WINDOW_SERVICE) as WindowManager
                wm.addView(layout, params)
                overlay = layout
            } catch (_: Exception) {
            }
        }
    }

    fun hideOverlay() {
        handler.post {
            val view = overlay ?: return@post
            try {
                val wm = getSystemService(WINDOW_SERVICE) as WindowManager
                wm.removeViewImmediate(view)
            } catch (_: Exception) {
            }
            overlay = null
        }
    }
}
