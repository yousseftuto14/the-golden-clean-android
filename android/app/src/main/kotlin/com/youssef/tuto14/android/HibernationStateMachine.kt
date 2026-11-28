package com.youssef.tuto14.android

import android.view.accessibility.AccessibilityEvent
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.net.Uri
import android.content.Intent
import android.view.accessibility.AccessibilityNodeInfo
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** États explicites et bornés : aucune boucle sans issue. */
enum class HState {
    IDLE, OPENING_APP_INFO, SEARCHING_FORCE_STOP, CONFIRMING_DIALOG,
    VERIFYING_STOPPED, NEXT_APP, COMPLETED, FAILURE, TIMEOUT, CANCELLED,
}

/**
 * File séquentielle d'arrêt via les réglages système et le service
 * d'accessibilité. Chaque état a un timeout ; l'annulation est immédiate ;
 * le succès n'est annoncé qu'après vérification réelle de l'arrêt.
 */
class HibernationStateMachine(
    private val service: GoldenCleanAccessibilityService,
    private val onEvent: (Map<String, Any?>) -> Unit,
    private val onDone: (List<Map<String, Any?>>) -> Unit,
) {
    private val handler = Handler(Looper.getMainLooper())
    private val timeoutRunnable = Runnable { onTimeout() }
    private val dateFormat = SimpleDateFormat("dd/MM HH:mm:ss", Locale.getDefault())
    private val successfulForceStopTexts = mutableSetOf<String>()
    private val successfulConfirmTexts = mutableSetOf<String>()
    private val dynamicWords by lazy { dynamicLabels() }
    private val results = mutableListOf<Map<String, Any?>>()

    private var packages: List<String> = emptyList()
    private var index = 0
    private var state = HState.IDLE
    private var finished = false

    companion object {
        private const val OPEN_TIMEOUT = 8000L
        private const val SEARCH_TIMEOUT = 10000L
        private const val CONFIRM_TIMEOUT = 8000L
        private const val VERIFY_TIMEOUT = 6000L

        private val forceStopWords = listOf(
            "force stop", "forcer l'arrêt", "forcer l'arret", "arrêt forcé",
            "arret force", "arrêt de force", "forzar detención",
            "forzar detencion", "إجبار على الإيقاف", "إيقاف إجباري",
            "beenden erzwingen", "zwangweise beenden", "forzatura",
        )
        private val confirmWords = listOf(
            "ok", "confirmer", "accepter", "continuer", "aceptar",
            "حسنا", "موافق", "bestätigen", "fortfahren", "confirm",
        )
    }

    fun start(packagesToStop: List<String>) {
        if (state != HState.IDLE) return
        packages = packagesToStop.distinct()
        results.clear()
        index = 0
        finished = false
        service.showOverlay()
        beginPackage()
    }

    fun cancel() {
        if (finished) return
        clearTimeout()
        state = HState.CANCELLED
        emit("CANCELLED", mapOf("message" to "Annulé par l'utilisateur."))
        complete()
    }

    fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (state == HState.IDLE || finished) return
        if (event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED &&
            event.eventType != AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED
        ) return
        handler.post { advance() }
    }

    private fun setState(next: HState) {
        state = next
        val pkg = packages.getOrNull(index) ?: ""
        emit(next.name, mapOf("packageName" to pkg, "index" to index + 1, "total" to packages.size))
    }

    private fun emit(stateName: String, extra: Map<String, Any?> = emptyMap()) {
        val event = linkedMapOf<String, Any?>(
            "at" to dateFormat.format(Date()),
            "state" to stateName,
        )
        event.putAll(extra)
        onEvent(event)
    }

    private fun scheduleTimeout(delay: Long) {
        handler.removeCallbacks(timeoutRunnable)
        handler.postDelayed(timeoutRunnable, delay)
    }

    private fun clearTimeout() = handler.removeCallbacks(timeoutRunnable)

    private fun onTimeout() {
        if (finished) return
        val reached = state.name
        state = HState.TIMEOUT
        finishPackage("bloqué", "Timeout à l'état $reached : aucune confirmation observée.")
    }

    private fun beginPackage() {
        if (finished) return
        if (index >= packages.size) {
            state = HState.COMPLETED
            complete()
            return
        }
        val pkg = packages[index]
        setState(HState.OPENING_APP_INFO)
        when {
            AppSafety.isCritical(service, pkg) -> {
                finishPackage("ignoré", "Application critique ou protégée : aucune action.")
                return
            }
            AppSafety.isAlreadyStopped(service, pkg) -> {
                finishPackage("ignoré", "Application déjà arrêtée : aucune action tentée.")
                return
            }
        }
        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
        intent.data = Uri.parse("package:$pkg")
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            service.startActivity(intent)
        } catch (e: Exception) {
            finishPackage("échec", "Ouverture des réglages impossible : ${e.message ?: "erreur inconnue"}")
            return
        }
        scheduleTimeout(OPEN_TIMEOUT)
    }

    private fun advance() {
        if (finished) return
        if (state == HState.OPENING_APP_INFO || state == HState.SEARCHING_FORCE_STOP) {
            if (state == HState.OPENING_APP_INFO) {
                setState(HState.SEARCHING_FORCE_STOP)
                scheduleTimeout(SEARCH_TIMEOUT)
            }
            val node = findUnique(forceStopWords, successfulForceStopTexts)
            if (node != null) {
                val text = node.text?.toString()?.trim()?.lowercase(Locale.getDefault()) ?: ""
                if (text.isNotEmpty()) successfulForceStopTexts.add(text)
                node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
                setState(HState.CONFIRMING_DIALOG)
                scheduleTimeout(CONFIRM_TIMEOUT)
                return
            }
        }
        if (state == HState.CONFIRMING_DIALOG) {
            val node = findUnique(confirmWords, successfulConfirmTexts)
            if (node != null) {
                val text = node.text?.toString()?.trim()?.lowercase(Locale.getDefault()) ?: ""
                if (text.isNotEmpty()) successfulConfirmTexts.add(text)
                node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
                setState(HState.VERIFYING_STOPPED)
                scheduleTimeout(VERIFY_TIMEOUT)
                handler.postDelayed({ verifyCurrent() }, 1500)
            }
        }
    }

    /** Résolution dynamique des libellés de réglages système, en complément du dictionnaire. */
    private fun dynamicLabels(): List<String> {
        val extra = mutableListOf<String>()
        try {
            val settingsContext = service.createPackageContext("com.android.settings", 0)
            val res = settingsContext.resources
            for (name in listOf(
                "force_stop", "force_stop_title", "force_stop_button",
                "force_stop_label", "app_info_force_stop",
            )) {
                val id = res.getIdentifier(name, "string", "com.android.settings")
                if (id != 0) extra.add(res.getString(id))
            }
        } catch (_: Exception) {
        }
        return extra
    }

    /** Un seul nœud correspondant et cliquable : jamais un clic ambigu. */
    private fun findUnique(
        words: List<String>,
        cache: Set<String>,
    ): AccessibilityNodeInfo? {
        val resolvedWords = words + dynamicWords
        val root = service.rootInActiveWindow ?: return null
        val matches = mutableListOf<AccessibilityNodeInfo>()
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        var visited = 0
        while (queue.isNotEmpty() && visited < 250) {
            val node = queue.removeFirst()
            visited++
            val text = (node.text?.toString() ?: node.contentDescription?.toString() ?: "")
                .trim()
                .lowercase(Locale.getDefault())
            if (text.isNotEmpty() && node.isClickable && node.isEnabled) {
                if (cache.any { text == it || text.contains(it) } ||
                    resolvedWords.any { text.contains(it.lowercase(Locale.getDefault())) }
                ) {
                    matches.add(node)
                }
            }
            for (i in 0 until node.childCount) {
                node.getChild(i)?.let { queue.addLast(it) }
            }
        }
        return if (matches.size == 1) matches.first() else null
    }

    private fun verifyCurrent() {
        if (finished || state != HState.VERIFYING_STOPPED) return
        val pkg = packages.getOrNull(index) ?: ""
        val stopped = AppSafety.isAlreadyStopped(service, pkg)
        val stillRunning = service.isPackageRunning(pkg)
        if (stopped && !stillRunning) {
            finishPackage("arrêté", "Arrêt confirmé par Android après validation du dialogue.")
        } else {
            finishPackage(
                "échec",
                "Dialogue confirmé mais arrêt non vérifié : Android peut refuser sans root.",
            )
        }
    }

    private fun finishPackage(status: String, message: String) {
        clearTimeout()
        val pkg = packages.getOrNull(index) ?: ""
        results.add(
            mapOf(
                "packageName" to pkg,
                "status" to status,
                "message" to message,
                "at" to dateFormat.format(Date()),
            )
        )
        emit(status, mapOf("packageName" to pkg, "status" to status, "message" to message))
        index++
        state = HState.NEXT_APP
        emit(HState.NEXT_APP.name, mapOf("index" to index + 1, "total" to packages.size))
        // Posting évite une récursion si toutes les applications sont ignorées.
        handler.post { beginPackage() }
    }

    private fun complete() {
        if (finished) return
        finished = true
        clearTimeout()
        service.hideOverlay()
        emit(HState.COMPLETED.name, mapOf("count" to results.size))
        onDone(results.toList())
    }
}
