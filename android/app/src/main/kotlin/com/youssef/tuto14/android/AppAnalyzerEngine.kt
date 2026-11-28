package com.youssef.tuto14.android

import android.app.ActivityManager
import android.app.AppOpsManager
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.Build
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Analyse hors UI thread. Une seule allégation par paquet, jamais de bitmap :
 * les métadonnées légères sont transférées telles quelles à Flutter.
 * Aucun root, aucune lecture de /data ou du cache privé d'une autre application.
 */
object AppAnalyzerEngine {
    private const val DAY_MS = 24L * 60 * 60 * 1000
    private val executor = Executors.newSingleThreadExecutor { r -> Thread(r, "golden-analyzer") }
    private val main = Handler(Looper.getMainLooper())

    fun analyze(context: Context, callback: (List<Map<String, Any?>>) -> Unit) {
        executor.execute {
            val result = try {
                build(context)
            } catch (e: Exception) {
                emptyList<Map<String, Any?>>()
            }
            main.post { callback(result) }
        }
    }

    /** RAM réelle de l'appareil, pour le moniteur affiché dans l'écran Hibernation. */
    fun memoryInfo(context: Context): Map<String, Any?> {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val info = ActivityManager.MemoryInfo()
        am.getMemoryInfo(info)
        val total = info.totalMem
        return mapOf(
            "totalMb" to (total / (1024 * 1024)),
            "availableMb" to (info.availMem / (1024 * 1024)),
            "thresholdMb" to (info.threshold / (1024 * 1024)),
            "lowMemory" to info.lowMemory,
            "percentUsed" to if (total > 0) (((total - info.availMem) * 100) / total) else 0,
        )
    }

    private fun usageAccess(context: Context): Boolean {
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

    private fun build(context: Context): List<Map<String, Any?>> {
        val pm = context.packageManager
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val dynamicProtected = AppSafety.dynamicallyProtected(context)

        // Signaux réels uniquement : usage 24 h lorsque l'utilisateur l'a activé.
        val lastUsed = HashMap<String, Long>()
        if (usageAccess(context)) {
            try {
                val usm = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
                val now = System.currentTimeMillis()
                (usm.queryUsageStats(UsageStatsManager.INTERVAL_DAILY, now - DAY_MS, now)
                    ?: emptyList()).forEach { stat ->
                    val previous = lastUsed[stat.packageName] ?: 0L
                    if (stat.lastTimeUsed > previous) lastUsed[stat.packageName] = stat.lastTimeUsed
                }
            } catch (_: Exception) {
            }
        }

        // Processus accessibles + mémoire PSS réelle, sans icônes ni bitmap.
        val running = HashMap<String, Pair<Double, String>>()
        try {
            val processes = am.runningAppProcesses ?: emptyList()
            val pids = processes.map { it.pid }.toIntArray()
            val infos = am.getProcessMemoryInfo(pids)
            processes.forEachIndexed { index, proc ->
                val name = proc.pkgList?.firstOrNull { it.isNotEmpty() }
                    ?: proc.processName.substringBefore(':')
                if (name.isEmpty()) return@forEachIndexed
                val mb = (infos.getOrNull(index)?.getTotalPss() ?: 0) / 1024.0
                val state = when (proc.importance) {
                    ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND -> "actif"
                    ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE -> "visible"
                    ActivityManager.RunningAppProcessInfo.IMPORTANCE_CACHED -> "en cache"
                    ActivityManager.RunningAppProcessInfo.IMPORTANCE_BACKGROUND -> "en arrière-plan"
                    else -> "inconnu"
                }
                val previous = running[name]
                if (previous == null || mb > previous.first) running[name] = Pair(mb, state)
            }
        } catch (_: Exception) {
        }

        val result = mutableListOf<Map<String, Any?>>()
        for (info in pm.getInstalledApplications(0)) {
            val name = info.packageName
            if (name.isEmpty() || name == context.packageName) continue
            val isSystem = (info.flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP)) != 0
            val protected = AppSafety.isProtected(context, name) || dynamicProtected.contains(name)
            val stopped = (info.flags and ApplicationInfo.FLAG_STOPPED) != 0
            val observed = running[name]
            val used = lastUsed[name] ?: 0L
            val candidate = !protected && !stopped && (observed != null || used > 0L)
            val category = when {
                observed != null -> "processus observé"
                used > 0L -> "utilisée récemment"
                stopped -> "déjà arrêtée"
                else -> "installée"
            }
            val label = try {
                pm.getApplicationLabel(info).toString()
            } catch (e: Exception) {
                name
            }
            result.add(
                mapOf(
                    "packageName" to name,
                    "appName" to label,
                    "isSystemApp" to isSystem,
                    "isRunningCandidate" to candidate,
                    "lastTimeUsed" to used,
                    "category" to category,
                    "isProtected" to protected,
                    "memoryMb" to (observed?.first ?: 0.0),
                    "state" to (observed?.second ?: if (stopped) "arrêtée" else "non observée"),
                    "stopped" to stopped,
                    "source" to if (observed != null) "processus" else if (used > 0L) "usage" else "installé",
                )
            )
        }
        return result.sortedWith(
            compareByDescending<Map<String, Any?>> { it["isRunningCandidate"] == true }
                .thenByDescending { it["lastTimeUsed"] as? Long ?: 0L }
                .thenBy { (it["appName"] as? String ?: "").lowercase(Locale.getDefault()) }
        ).take(200)
    }
}
