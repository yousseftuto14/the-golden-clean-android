package com.youssef.tuto14.android

import android.app.ActivityManager
import android.app.AppOpsManager
import android.app.DownloadManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.usage.UsageStats
import android.app.usage.UsageStatsManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.TrafficStats
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** Résultat réel d'un nettoyage : octets mesurés, fichiers, et détail par catégorie. */
data class CleanOutcome(
    val freed: Long,
    val count: Int,
    val categoryBytes: Map<String, Long>,
)

class DeviceStatsPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private var progressChannel: EventChannel? = null
    private var progressSink: EventChannel.EventSink? = null
    private lateinit var context: Context
    private val executor = Executors.newSingleThreadExecutor()
    private val scanExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val scanCancel = AtomicBoolean(false)
    private val scanBusy = AtomicBoolean(false)
    private var lastProgressAt = 0L
    private var lastScan: MutableMap<String, List<File>> = mutableMapOf()
    private val logFile: File
        get() = File(context.filesDir, "clean_log.txt")
    private val versionHistoryFile: File
        get() = File(context.filesDir, "version_history.txt")
    private val dateFormat = SimpleDateFormat("dd/MM HH:mm:ss", Locale.getDefault())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "com.youssef.tuto14/stats")
        channel.setMethodCallHandler(this)
        // Progression réelle des analyses, canal distinct du canal des stats.
        progressChannel = EventChannel(binding.binaryMessenger, TOOLS_PROGRESS_CHANNEL)
        progressChannel?.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                progressSink = events
            }

            override fun onCancel(arguments: Any?) {
                progressSink = null
            }
        })
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        progressChannel?.setStreamHandler(null)
        progressChannel = null
        progressSink = null
        executor.shutdown()
        scanExecutor.shutdown()
    }

    /** Progression honnête : nombre réel de fichiers examinés, jamais un pourcentage inventé.
     *  Le sink EventChannel est toujours notifié sur le thread principal. */
    private fun emitProgress(done: Int, phase: String, force: Boolean = false) {
        val now = System.currentTimeMillis()
        // Throttling réel : au plus une mise à jour toutes les 120 ms, sauf
        // finale. Le nombre envoyé reste le nombre réel de fichiers lus.
        if (!force && now - lastProgressAt < PROGRESS_THROTTLE_MS) return
        lastProgressAt = now
        mainHandler.post {
            try {
                progressSink?.success(mapOf("phase" to phase, "done" to done))
            } catch (e: Exception) {
                android.util.Log.d("DeviceStatsPlugin", "Progress non livré: ${e.message}")
            }
        }
    }

    /** Aucune erreur ne doit rester silencieuse : Dart reçoit toujours un code lisible. */
    private fun safeCall(result: MethodChannel.Result, method: String, block: () -> Any?) {
        try {
            result.success(block())
        } catch (e: SecurityException) {
            result.error(
                "PERMISSION_DENIED",
                e.message ?: "Accès refusé par Android pendant $method.",
                null,
            )
        } catch (e: Exception) {
            result.error(
                "OPERATION_FAILED",
                e.message ?: "Échec de $method.",
                null,
            )
        }
    }

    /**
     * Toute analyse est exécutée sur `scanExecutor`, jamais sur le thread UI.
     * Le résultat est publié sur le thread principal et un verrou interdit deux
     * analyses concurrentes du même périmètre.
     */
    private fun runScan(
        method: String,
        result: MethodChannel.Result,
        block: () -> Map<String, Any?>,
    ) {
        if (!scanBusy.compareAndSet(false, true)) {
            result.success(failureMap("Une analyse est déjà en cours. Attends la fin avant de recommencer."))
            return
        }
        // Le drapeau d'annulation est réinitialisé quand l'analyse est acceptée,
        // pas dans le thread de scan : une annulation immédiate reste honorée.
        scanCancel.set(false)
        scanExecutor.execute {
            val outcome = try {
                block()
            } catch (e: SecurityException) {
                failureMap(e.message ?: "Accès refusé par Android pendant $method.")
            } catch (e: Exception) {
                android.util.Log.e("DeviceStatsPlugin", "Échec de $method", e)
                failureMap(e.message ?: "Échec de $method.")
            } finally {
                scanBusy.set(false)
            }
            mainHandler.post { result.success(outcome) }
        }
    }

    private fun failureMap(message: String): Map<String, Any?> = mapOf(
        "items" to emptyList<Any>(),
        "scanned" to 0,
        "skipped" to 0,
        "truncated" to false,
        "hasAccess" to false,
        "cancelled" to false,
        "error" to message,
    )

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStats" -> result.success(getStats())
            "getProcesses" -> safeCall(result, "getProcesses") { getProcesses() }
            "getUsageStatsState" -> safeCall(result, "getUsageStatsState") {
                mapOf("granted" to hasUsageStatsAccess())
            }
            "cleanCaches" -> result.success(cleanFiles(listOf("app_cache")).freed)
            "scanCleanables" -> result.success(scanCleanables())
            "cleanSelected" -> {
                val ids = call.argument<List<String>>("ids") ?: emptyList()
                val outcome = cleanFiles(ids)
                result.success(
                    mapOf(
                        "freedBytes" to outcome.freed,
                        "deletedFiles" to outcome.count,
                        "entries" to recentEntries(ids, outcome.freed, outcome.count),
                        // Mesure réelle par catégorie, pour le camembert Dart.
                        "categoryBytes" to outcome.categoryBytes,
                    )
                )
            }
            "getCleanLog" -> result.success(readLog())
            "hasStorageAccess" -> result.success(hasStorageAccess())
            "requestStorageAccess" -> {
                requestStorageAccess()
                result.success(null)
            }
            "showNotification" -> result.success(
                showNotification(
                    call.argument<String>("title") ?: "The Golden Clean",
                    call.argument<String>("body") ?: "",
                    call.argument<String>("url") ?: "",
                    call.argument<String>("downloadUrl") ?: "",
                    call.argument<String>("assetName") ?: "",
                )
            )
            "getDownloadsDirectory" -> result.success(getDownloadsDirectory())
            "getAppInfo" -> result.success(getAppInfo())
            "installApk" -> result.success(installApk(call.argument<String>("path")))
            "openUrl" -> result.success(openUrl(call.argument<String>("url")))
            // Toutes les analyses passent par le même exécuteur : le hachage
            // SHA-256 ne bloque plus le thread UI (freeze puis ANR).
            "scanDuplicates" -> runScan("scanDuplicates", result) { scanDuplicates() }
            "scanFuzzyDuplicates" ->
                runScan("scanFuzzyDuplicates", result) { scanFuzzyDuplicates() }
            "cancelFuzzyScan" -> result.success(cancelFuzzyScan())
            "showSessionNotification" -> result.success(
                showSessionNotification(
                    call.argument<String>("title") ?: "The Golden Clean",
                    call.argument<String>("body") ?: "",
                )
            )
            "logEvent" -> result.success(
                logEvent(
                    call.argument<String>("action") ?: "INFO",
                    call.argument<String>("detail") ?: "",
                )
            )
            "scanLargeFiles" -> runScan("scanLargeFiles", result) { scanLargeFiles() }
            "deletePaths" -> safeCall(result, "deletePaths") {
                deletePaths(call.argument<List<String>>("paths") ?: emptyList())
            }
            "getWhitelist" -> safeCall(result, "getWhitelist") { getWhitelist() }
            "setWhitelist" -> safeCall(result, "setWhitelist") {
                setWhitelist(call.argument<List<String>>("paths") ?: emptyList())
            }
            "quarantineFile" -> safeCall(result, "quarantineFile") {
                quarantineFile(call.argument<String>("path") ?: "")
            }
            "restoreQuarantine" -> safeCall(result, "restoreQuarantine") {
                restoreQuarantine(call.argument<String>("name") ?: "")
            }
            "exportLog" -> safeCall(result, "exportLog") {
                exportLog(call.argument<String>("format") ?: "txt")
            }
            "getQuarantine" -> safeCall(result, "getQuarantine") { getQuarantine() }
            "listTrash" -> safeCall(result, "listTrash") { listTrash() }
            "emptyTrash" -> safeCall(result, "emptyTrash") { emptyTrash() }
            "getVersionHistory" -> result.success(getVersionHistory())
            else -> result.notImplemented()
        }
    }

    private fun getAppInfo(): Map<String, Any> {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        recordVersion(info.versionName ?: "")
        return mapOf(
            "packageName" to context.packageName,
            "versionName" to (info.versionName ?: ""),
            "versionCode" to info.longVersionCode,
        )
    }

    private fun getStats(): Map<String, Any> {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mem = ActivityManager.MemoryInfo()
        am.getMemoryInfo(mem)
        val total = mem.totalMem
        val avail = mem.availMem
        val used = (total - avail).coerceAtLeast(0)
        val memPercent = if (total > 0) used * 100.0 / total else 0.0

        val stat = StatFs(context.filesDir.path)
        val storageTotal = stat.blockCountLong * stat.blockSizeLong
        val storageFree = stat.availableBlocksLong * stat.blockSizeLong

        var batteryPercent = -1.0
        var charging = false
        try {
            val battery =
                context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            val level = battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
            val scale = battery?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
            if (level >= 0 && scale > 0) batteryPercent = level * 100.0 / scale
            val plugged = battery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
            charging = plugged != 0
        } catch (_: Exception) {
        }

        val info = context.packageManager.getPackageInfo(context.packageName, 0)

        return mapOf(
            "cpuPercent" to readCpuUsage(),
            "totalMemory" to total,
            "usedMemory" to used,
            "freeMemory" to avail,
            "memoryPercent" to memPercent,
            "rxBytes" to TrafficStats.getTotalRxBytes().coerceAtLeast(0),
            "txBytes" to TrafficStats.getTotalTxBytes().coerceAtLeast(0),
            "totalStorage" to storageTotal,
            "freeStorage" to storageFree,
            "batteryPercent" to batteryPercent,
            "isCharging" to charging,
            "versionName" to (info.versionName ?: ""),
            "packageName" to context.packageName,
        )
    }

    private fun readCpuLine(): LongArray {
        val line = File("/proc/stat").bufferedReader().use { it.readLine() }
            ?: return longArrayOf(0, 0)
        val parts = line.trim().split(Regex("\\s+"))
        var total = 0L
        var idle = 0L
        for (i in 1 until parts.size) {
            val value = parts[i].toLongOrNull() ?: continue
            total += value
            if (i == 4 || i == 5) idle += value
        }
        return longArrayOf(total, idle)
    }

    private fun readCpuUsage(): Double {
        return try {
            val first = executor.submit<LongArray> { readCpuLine() }
                .get(500, TimeUnit.MILLISECONDS)
            Thread.sleep(150)
            val second = readCpuLine()
            val deltaTotal = second[0] - first[0]
            val deltaIdle = second[1] - first[1]
            if (deltaTotal <= 0) 0.0
            else ((1.0 - deltaIdle.toDouble() / deltaTotal.toDouble()) * 100.0)
                .coerceIn(0.0, 100.0)
        } catch (_: Exception) {
            0.0
        }
    }

    /** Vrai seulement si l'utilisateur a activé l'accès aux usages dans Android. */
    private fun hasUsageStatsAccess(): Boolean = try {
        val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                android.os.Process.myUid(),
                context.packageName,
            )
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                android.os.Process.myUid(),
                context.packageName,
            )
        }
        mode == AppOpsManager.MODE_ALLOWED
    } catch (e: Exception) {
        android.util.Log.d("DeviceStatsPlugin", "UsageStats inaccessible: ${e.message}")
        false
    }

    private fun labelFor(pkg: String): String = try {
        val info = context.packageManager.getApplicationInfo(pkg, 0)
        context.packageManager.getApplicationLabel(info).toString()
    } catch (e: Exception) {
        pkg
    }

    private fun isSystemPackage(rawName: String, pkg: String): Boolean {
        if (rawName.startsWith("android.") || rawName.startsWith("com.android.")) return true
        return try {
            val info = context.packageManager.getApplicationInfo(pkg, 0)
            (info.flags and
                (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP)) != 0
        } catch (e: Exception) {
            false
        }
    }

    /**
     * Liste honnête des observations disponibles SANS root :
     *  - ActivityManager ne renvoie plus que notre propre processus depuis Android 5 ;
     *    son PSS est mesuré réellement ;
     *  - UsageStatsManager (si l'utilisateur l'a activé) fournit les applications
     *    récemment utilisées, avec libellé PackageManager ; leur PSS n'est PAS
     *    lisible sans root, donc .0 signifie « non mesurable », jamais une estimation.
     * Aucune icône n'est envoyée dans le MethodChannel.
     */
    private fun getProcesses(): List<Map<String, Any>> {
        val result = LinkedHashMap<String, Map<String, Any>>()
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager

        val running = try {
            am.runningAppProcesses
        } catch (e: Exception) {
            null
        }
        running?.forEach { process ->
            val pssKb = try {
                am.getProcessMemoryInfo(intArrayOf(process.pid))
                    .firstOrNull()?.totalPss ?: 0
            } catch (e: Exception) {
                0
            }
            val rawName = process.processName ?: "inconnu"
            val pkg = if (rawName == context.packageName) {
                context.packageName
            } else {
                rawName.substringBefore(":")
            }
            result["pid:${process.pid}:$rawName"] = mapOf(
                "pid" to process.pid,
                "name" to rawName,
                "label" to labelFor(pkg),
                "packageName" to pkg,
                "memoryMb" to pssKb / 1024.0,
                "isSystem" to isSystemPackage(rawName, pkg),
                "source" to "activity_manager",
            )
        }

        if (hasUsageStatsAccess()) {
            val usageManager =
                context.getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager
            val now = System.currentTimeMillis()
            val recent = try {
                usageManager?.queryUsageStats(
                    UsageStatsManager.INTERVAL_BEST,
                    now - RECENT_WINDOW_MS,
                    now,
                )
            } catch (e: Exception) {
                null
            }
            val latest = LinkedHashMap<String, UsageStats>()
            recent?.forEach { stat ->
                val pkg = stat.packageName ?: return@forEach
                if (pkg == context.packageName) return@forEach
                val previous = latest[pkg]
                if (previous == null || stat.lastTimeUsed > previous.lastTimeUsed) {
                    latest[pkg] = stat
                }
            }
            latest.values
                .sortedByDescending { it.lastTimeUsed }
                .take(MAX_RECENT_APPS)
                .forEach { stat ->
                    val pkg = stat.packageName
                    val key = "usage:$pkg"
                    if (result.containsKey(key)) return@forEach
                    result[key] = mapOf(
                        "pid" to 0,
                        "name" to pkg,
                        "label" to labelFor(pkg),
                        "packageName" to pkg,
                        "memoryMb" to 0.0,
                        "isSystem" to isSystemPackage(pkg, pkg),
                        "source" to "usage_stats",
                    )
                }
        }

        return result.values
            .sortedByDescending { it["memoryMb"] as Double }
            .take(MAX_VISIBLE_PROCESSES)
    }

    private fun hasStorageAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            ContextCompat.checkSelfPermission(
                context,
                android.Manifest.permission.WRITE_EXTERNAL_STORAGE,
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun requestStorageAccess() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val intent = Intent(
                Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                Uri.parse("package:${context.packageName}"),
            )
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                context.startActivity(intent)
            } catch (_: Exception) {
            }
        }
    }

    private fun collectFiles(dir: File): List<File> {
        if (!dir.exists() || !dir.isDirectory) return emptyList()
        return dir.walkTopDown().filter { it.isFile }.toList()
    }

    private fun category(
        id: String,
        title: String,
        description: String,
        dirs: List<File>,
        requiresAccess: Boolean,
    ): Map<String, Any> {
        val files = dirs.flatMap { collectFiles(it) }.distinctBy { it.path }
        lastScan[id] = files
        return mapOf(
            "id" to id,
            "title" to title,
            "description" to description,
            "fileCount" to files.size,
            "bytes" to files.fold(0L) { acc, file -> acc + file.length() },
            "requiresStorageAccess" to requiresAccess,
            "samples" to files.take(3).map { it.name },
        )
    }

    private fun scanCleanables(): List<Map<String, Any>> {
        val categories = mutableListOf<Map<String, Any>>()
        categories.add(
            category(
                "app_cache",
                "Cache de The Golden Clean",
                "Fichiers temporaires créés par l'application elle-même. Toujours sûr.",
                listOf(context.cacheDir, context.codeCacheDir, context.externalCacheDir)
                    .filterNotNull(),
                false,
            )
        )

        if (!hasStorageAccess()) return categories

        val root = Environment.getExternalStorageDirectory()
        val thumbnails = listOf(
            File(root, "DCIM/.thumbnails"),
            File(root, "Pictures/.thumbnails"),
            File(root, "Movies/.thumbnails"),
        )
        categories.add(
            category(
                "thumbnails",
                "Miniatures d'images et vidéos",
                "Vignettes recalculées automatiquement par Android. Aucune photo supprimée.",
                thumbnails,
                true,
            )
        )

        val dataDir = File(root, "Android/data")
        val appCaches = dataDir.listFiles()
            ?.map { File(it, "cache") }
            ?.filter { it.exists() }
            ?: emptyList()
        categories.add(
            category(
                "app_caches",
                "Caches publics des applications",
                "Dossiers cache accessibles dans Android/data. Les données personnelles ne sont pas touchées.",
                appCaches,
                true,
            )
        )

        val tempFiles = mutableListOf<File>()
        val tempExtensions = setOf("tmp", "temp", "part", "crdownload", "thumbs.db", ".ds_store")
        for (name in listOf("Download", "Documents", "DCIM", "Pictures", "Movies", "Music")) {
            val dir = File(root, name)
            if (!dir.exists()) continue
            dir.walkTopDown().maxDepth(4).filter { it.isFile }.forEach { file ->
                val lower = file.name.lowercase(Locale.getDefault())
                if (tempExtensions.any { lower.endsWith(it) }) tempFiles.add(file)
            }
        }
        lastScan["temp_files"] = tempFiles
        categories.add(
            mapOf(
                "id" to "temp_files",
                "title" to "Fichiers résiduels",
                "description" to "Fichiers .tmp, .part et vignettes obsolètes laissés par les téléchargements.",
                "fileCount" to tempFiles.size,
                "bytes" to tempFiles.fold(0L) { acc, file -> acc + file.length() },
                "requiresStorageAccess" to true,
                "samples" to tempFiles.take(3).map { it.name },
            )
        )

        val apks = File(root, "Download")
            .listFiles { file -> file.isFile && file.name.lowercase(Locale.getDefault()).endsWith(".apk") }
            ?.toList()
            ?: emptyList()
        lastScan["old_apks"] = apks
        categories.add(
            mapOf(
                "id" to "old_apks",
                "title" to "Anciens installateurs téléchargés",
                "description" to "Fichiers APK dans Téléchargements. Optionnel : décoche si tu veux les garder.",
                "fileCount" to apks.size,
                "bytes" to apks.fold(0L) { acc, file -> acc + file.length() },
                "requiresStorageAccess" to true,
                "samples" to apks.take(3).map { it.name },
            )
        )

        val cutoff = System.currentTimeMillis() - 180L * 24 * 60 * 60 * 1000
        val oldDownloads = File(root, "Download")
            .walkTopDown().maxDepth(3).filter { it.isFile && it.lastModified() < cutoff }
            .toList()
        lastScan["old_downloads"] = oldDownloads
        categories.add(
            mapOf(
                "id" to "old_downloads",
                "title" to "Téléchargements anciens",
                "description" to "Fichiers non ouverts depuis plus de 180 jours. Vérifie avant de cocher.",
                "fileCount" to oldDownloads.size,
                "bytes" to oldDownloads.fold(0L) { acc, file -> acc + file.length() },
                "requiresStorageAccess" to true,
                "samples" to oldDownloads.take(3).map { it.name },
            )
        )

        val oldScreenshots = File(root, "DCIM/Screenshots")
            .listFiles { file -> file.isFile && file.lastModified() < cutoff }
            ?.toList()
            ?: emptyList()
        lastScan["old_screenshots"] = oldScreenshots
        categories.add(
            mapOf(
                "id" to "old_screenshots",
                "title" to "Anciennes captures d'écran",
                "description" to "Captures de plus de 180 jours. Non cochées par défaut.",
                "fileCount" to oldScreenshots.size,
                "bytes" to oldScreenshots.fold(0L) { acc, file -> acc + file.length() },
                "requiresStorageAccess" to true,
                "samples" to oldScreenshots.take(3).map { it.name },
            )
        )

        return categories
    }

    private fun appendLog(action: String, detail: String) {
        try {
            logFile.appendText("${dateFormat.format(Date())}|$action|$detail\n")
        } catch (_: Exception) {
        }
    }

    private fun readLog(): List<Map<String, Any>> {
        if (!logFile.exists()) return emptyList()
        return logFile.readLines()
            .asReversed()
            .take(120)
            .mapNotNull { line ->
                val parts = line.split("|", limit = 3)
                if (parts.size == 3) {
                    mapOf("time" to parts[0], "action" to parts[1], "detail" to parts[2])
                } else {
                    null
                }
            }
    }

    private fun recentEntries(
        ids: List<String>,
        freed: Long,
        count: Int,
    ): List<Map<String, Any>> {
        return readLog().take(ids.size + 1).map {
            mapOf(
                "time" to it["time"].toString(),
                "action" to it["action"].toString(),
                "detail" to it["detail"].toString(),
            )
        } + listOf(
            mapOf(
                "time" to dateFormat.format(Date()),
                "action" to "TOTAL",
                "detail" to "$count fichiers supprimés, ${freed / 1024} Ko libérés",
            )
        )
    }

    private fun cleanFiles(ids: List<String>): CleanOutcome {
        if (lastScan.isEmpty()) scanCleanables()
        var freed = 0L
        var count = 0
        val perCategory = mutableMapOf<String, Long>()
        for (id in ids) {
            val files = lastScan[id] ?: continue
            var categoryFreed = 0L
            var categoryCount = 0
            for (file in files) {
                try {
                    if (file.exists() && file.isFile) {
                        val size = file.length()
                        if (file.delete()) {
                            freed += size
                            categoryFreed += size
                            count++
                            categoryCount++
                        }
                    }
                } catch (_: Exception) {
                }
            }
            if (categoryFreed > 0L) perCategory[id] = categoryFreed
            appendLog(id, "$categoryCount fichiers, ${categoryFreed / 1024} Ko libérés")
        }
        appendLog("NETTOYAGE", "Terminé : $count fichiers, ${freed / 1024} Ko libérés")
        return CleanOutcome(freed, count, perCategory)
    }

    private fun getDownloadsDirectory(): String {
        return Environment
            .getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            .absolutePath
    }

    private fun showNotification(
        title: String,
        body: String,
        url: String,
        downloadUrl: String,
        assetName: String,
    ): Boolean {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(
                context,
                android.Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "youssef_tuto14_updates"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val existing = manager.getNotificationChannel(channelId)
            if (existing == null) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        channelId,
                        "Mises à jour The Golden Clean",
                        NotificationManager.IMPORTANCE_DEFAULT,
                    )
                )
            }
        }

        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val githubPending: PendingIntent? = if (url.isNotBlank()) {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            PendingIntent.getActivity(context, 1002, intent, flags)
        } else {
            null
        }
        val downloadIntent = Intent(context, UpdateActionReceiver::class.java).apply {
            action = UpdateActionReceiver.ACTION_DOWNLOAD
            putExtra("url", downloadUrl)
            putExtra("name", assetName)
        }
        val downloadPending = PendingIntent.getBroadcast(context, 1003, downloadIntent, flags)

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setContentIntent(githubPending ?: downloadPending)
        if (githubPending != null) {
            builder.addAction(
                android.R.drawable.ic_menu_view,
                "GitHub",
                githubPending,
            )
        }
        builder.addAction(
            android.R.drawable.stat_sys_download,
            "Telecharger",
            downloadPending,
        )
        manager.notify(1001, builder.build())
        return true
    }

    private fun installApk(path: String?): Boolean {
        if (path.isNullOrEmpty()) return false
        val file = File(path)
        if (!file.exists()) return false
        return try {
            val uri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openUrl(url: String?): Boolean {
        if (url.isNullOrEmpty()) return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun formatBytes(bytes: Long): String {
        if (bytes <= 0) return "0 octet"
        val units = arrayOf("octets", "Ko", "Mo", "Go", "To")
        val exp = minOf((Math.log(bytes.toDouble()) / Math.log(1024.0)).toInt(), units.size - 1)
        val value = bytes / Math.pow(1024.0, exp.toDouble())
        return String.format(Locale.getDefault(), "%.1f %s", value, units[exp])
    }

    private fun publicRoots(): List<File> {
        val base = Environment.getExternalStorageDirectory()
        return listOf(
            File(base, Environment.DIRECTORY_DOWNLOADS),
            File(base, Environment.DIRECTORY_DOCUMENTS),
            File(base, Environment.DIRECTORY_DCIM),
            File(base, Environment.DIRECTORY_PICTURES),
            File(base, Environment.DIRECTORY_MOVIES),
            File(base, Environment.DIRECTORY_MUSIC),
        ).filter { it.exists() }
    }

    /**
     * Hachage par blocs de 8 Mo : aucun fichier n'est chargé en mémoire d'un
     * coup. Le digest est réinitialisé pour chaque fichier. Renvoie null si la
     * lecture échoue, afin que l'appelant puisse compter les fichiers ignorés.
     */
    private fun sha256(file: File): String? {
        val digest = MessageDigest.getInstance("SHA-256")
        digest.reset()
        val buffer = ByteArray(HASH_CHUNK_BYTES)
        try {
            file.inputStream().use { input ->
                while (true) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    if (read > 0) digest.update(buffer, 0, read)
                }
            }
        } catch (e: Exception) {
            return null
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private val storageAccessMessage: String
        get() = "Autorisation « Tous les fichiers » non accordée : aucun dossier " +
            "public n'est lisible. Ouvre les réglages depuis À propos."

    private fun scanDuplicates(): Map<String, Any?> {
        if (!hasStorageAccess()) {
            return mapOf(
                "items" to emptyList<Any>(),
                "scanned" to 0,
                "skipped" to 0,
                "truncated" to false,
                "hasAccess" to false,
                "cancelled" to false,
                "error" to storageAccessMessage,
            )
        }
        val groups = HashMap<String, MutableList<File>>()
        var scanned = 0
        var skipped = 0
        var truncated = false
        var cancelled = false
        outer@ for (root in publicRoots()) {
            for (file in root.walkTopDown().maxDepth(4)) {
                if (scanCancel.get()) {
                    cancelled = true
                    break@outer
                }
                if (!file.isFile) continue
                if (scanned >= MAX_FILES_SCANNED) {
                    truncated = true
                    break@outer
                }
                val size = try { file.length() } catch (e: Exception) { skipped++; continue }
                if (size < MIN_DUPLICATE_BYTES || size > MAX_DUPLICATE_BYTES) continue
                if (isWhitelisted(file.absolutePath)) continue
                val hash = sha256(file)
                if (hash == null) {
                    skipped++
                    continue
                }
                scanned++
                groups.getOrPut("$size:$hash") { mutableListOf() }.add(file)
                if (scanned % 25 == 0) emitProgress(scanned, "doublons")
            }
        }
        emitProgress(scanned, "doublons", force = true)
        val items = groups.entries
            .filter { it.value.size > 1 }
            .sortedByDescending { it.value.firstOrNull()?.length() ?: 0L }
            .take(MAX_DUPLICATE_GROUPS)
            .map { (key, files) ->
                mapOf(
                    "hash" to key.substringAfter(':'),
                    "size" to (key.substringBefore(':').toLongOrNull() ?: 0L),
                    "count" to files.size,
                    "paths" to files.take(MAX_PATHS_PER_GROUP).map { it.absolutePath },
                    "modified" to (files.firstOrNull()?.lastModified() ?: 0L),
                )
            }
        return mapOf(
            "items" to items,
            "scanned" to scanned,
            "skipped" to skipped,
            "truncated" to truncated,
            "hasAccess" to true,
            "cancelled" to cancelled,
            "error" to null,
        )
    }

    // ---------- Doublons flous : noms proches, sans toucher au mode hash ----------

    private data class FuzzyCandidate(
        val file: File,
        val normalized: String,
        val extension: String,
    )

    private fun normalizedName(name: String): String {
        var value = name.lowercase(Locale.ROOT)
        value = value.replace(Regex("""[_\u00a0]+"""), " ")
        // Même règle que le helper Dart : extension intacte, base normalisée.
        val dot = value.lastIndexOf('.')
        val base = if (dot > 0) value.substring(0, dot) else value
        val extension = if (dot > 0) value.substring(dot) else ""
        var normalized = base
        normalized = normalized.replace(Regex("""\s*\(\s*\d+\s*\)\s*"""), " ")
        normalized = normalized.replace(Regex("""\s*\[\s*\d+\s*\]\s*"""), " ")
        normalized = normalized.replace(
            Regex("""\s*[-–—]?\s*(copie|copy|copia|kopya)\s*\d*\s*$"""),
            " ",
        )
        normalized = normalized.replace(Regex("""\s*[-–—]\s*(copie|copy)\b.*$"""), " ")
        return normalized.replace(Regex("""\s+"""), " ").trim() + extension
    }

    /** Levenshtein exact, borné à 120 caractères pour garder la réponse rapide. */
    private fun levenshtein(first: String, second: String): Int {
        val a = first.take(120)
        val b = second.take(120)
        if (a == b) return 0
        var previous = IntArray(b.length + 1) { it }
        var current = IntArray(b.length + 1)
        for (i in 1..a.length) {
            current[0] = i
            for (j in 1..b.length) {
                val cost = if (a[i - 1] == b[j - 1]) 0 else 1
                current[j] = minOf(current[j - 1] + 1, previous[j] + 1, previous[j - 1] + cost)
            }
            val swap = previous
            previous = current
            current = swap
        }
        return previous[b.length]
    }

    private fun nameSimilarity(a: String, b: String): Double {
        val longest = maxOf(a.length, b.length)
        if (longest == 0) return 1.0
        return (1.0 - levenshtein(a, b).toDouble() / longest.toDouble()).coerceIn(0.0, 1.0)
    }

    private fun cancelFuzzyScan(): Boolean {
        scanCancel.set(true)
        return true
    }

    private fun scanFuzzyDuplicates(): Map<String, Any?> {
        if (!hasStorageAccess()) {
            return mapOf(
                "items" to emptyList<Any>(),
                "scanned" to 0,
                "skipped" to 0,
                "truncated" to false,
                "hasAccess" to false,
                "cancelled" to false,
                "error" to storageAccessMessage,
            )
        }
        val buckets = HashMap<String, MutableList<MutableList<FuzzyCandidate>>>()
        val groups = mutableListOf<MutableList<FuzzyCandidate>>()
        var scanned = 0
        var skipped = 0
        var truncated = false
        var cancelled = false

        outer@ for (root in publicRoots()) {
            for (file in root.walkTopDown().maxDepth(4)) {
                if (scanCancel.get()) {
                    cancelled = true
                    break@outer
                }
                if (!file.isFile) continue
                if (scanned >= MAX_FILES_SCANNED) {
                    truncated = true
                    break@outer
                }
                val size = try { file.length() } catch (e: Exception) { skipped++; continue }
                if (size < MIN_DUPLICATE_BYTES || size > MAX_DUPLICATE_BYTES) continue
                if (isWhitelisted(file.absolutePath)) continue
                val normalized = normalizedName(file.name)
                if (normalized.length < 3) continue
                val extension = file.name.substringAfterLast('.', "")
                val candidate = FuzzyCandidate(file, normalized, extension)
                val key = normalized.take(10) + "|" + extension
                val bucket = buckets.getOrPut(key) { mutableListOf() }
                var target: MutableList<FuzzyCandidate>? = null
                for (group in bucket.takeLast(12)) {
                    for (member in group) {
                        val memberSize = try { member.file.length() } catch (e: Exception) { 0L }
                        val ratio = if (memberSize > 0 && size > 0) {
                            maxOf(memberSize, size).toDouble() / minOf(memberSize, size).toDouble()
                        } else {
                            Double.MAX_VALUE
                        }
                        if (ratio <= 1.3 && nameSimilarity(member.normalized, normalized) >= 0.80) {
                            target = group
                            break
                        }
                    }
                    if (target != null) break
                }
                if (target != null && target!!.size < MAX_PATHS_PER_GROUP) {
                    target!!.add(candidate)
                } else {
                    if (target != null) truncated = true
                    val group = mutableListOf(candidate)
                    bucket.add(group)
                    groups.add(group)
                }
                scanned++
                if (scanned % 25 == 0) emitProgress(scanned, "doublons flous")
            }
        }
        emitProgress(scanned, "doublons flous", force = true)
        val items = groups
            .filter { it.size > 1 }
            .map { group ->
                var lowest = 1.0
                for (i in group.indices) {
                    for (j in i + 1 until group.indices.last + 1) {
                        lowest = minOf(lowest, nameSimilarity(group[i].normalized, group[j].normalized))
                    }
                }
                mapOf(
                    "names" to group.map { it.file.name },
                    "paths" to group.map { it.file.absolutePath },
                    "sizes" to group.map { it.file.length() },
                    "size" to (group.firstOrNull()?.file?.length() ?: 0L),
                    "count" to group.size,
                    "score" to lowest,
                    "modified" to (group.firstOrNull()?.file?.lastModified() ?: 0L),
                )
            }
            .sortedByDescending { it["score"] as Double }
            .take(MAX_DUPLICATE_GROUPS)
        return mapOf(
            "items" to items,
            "scanned" to scanned,
            "skipped" to skipped,
            "truncated" to truncated,
            "hasAccess" to true,
            "cancelled" to cancelled,
            "error" to null,
        )
    }

    // ---------- Minuteur de session : notification locale et journal ----------

    private fun showSessionNotification(title: String, body: String): Boolean {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(
                context,
                android.Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "youssef_tuto14_session"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager.getNotificationChannel(channelId) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    channelId,
                    "Fin de session The Golden Clean",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply { description = "Aucune action automatique, aucun nettoyage lancé seul." }
            )
        }
        val intent = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val pending = if (intent != null) {
            PendingIntent.getActivity(
                context,
                2004,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        } else {
            null
        }
        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
        if (pending != null) builder.setContentIntent(pending)
        manager.notify(2003, builder.build())
        return true
    }

    private fun logEvent(action: String, detail: String): Boolean {
        appendLog(action.take(40).replace("|", " ").replace("\n", " "), detail.take(400).replace("\n", " "))
        return true
    }

    private fun scanLargeFiles(): Map<String, Any?> {
        if (!hasStorageAccess()) {
            return mapOf(
                "items" to emptyList<Any>(),
                "scanned" to 0,
                "skipped" to 0,
                "truncated" to false,
                "hasAccess" to false,
                "error" to storageAccessMessage,
            )
        }
        val cutoff = System.currentTimeMillis() - LARGE_FILE_AGE_DAYS * 24 * 60 * 60 * 1000
        val items = mutableListOf<Map<String, Any>>()
        var scanned = 0
        var skipped = 0
        var truncated = false
        outer@ for (root in publicRoots()) {
            for (file in root.walkTopDown().maxDepth(5)) {
                if (!file.isFile) continue
                if (scanned >= MAX_FILES_SCANNED) {
                    truncated = true
                    break@outer
                }
                val size = try { file.length() } catch (e: Exception) { skipped++; continue }
                if (size < MIN_LARGE_BYTES) continue
                if (isWhitelisted(file.absolutePath)) continue
                scanned++
                items.add(
                    mapOf(
                        "path" to file.absolutePath,
                        "name" to file.name,
                        "size" to size,
                        "modified" to file.lastModified(),
                        "old" to (file.lastModified() < cutoff),
                    )
                )
                if (scanned % 25 == 0) emitProgress(scanned, "gros fichiers")
            }
        }
        emitProgress(scanned, "gros fichiers", force = true)
        return mapOf(
            "items" to items.sortedByDescending { it["size"] as Long }.take(MAX_LARGE_FILES),
            "scanned" to scanned,
            "skipped" to skipped,
            "truncated" to truncated,
            "hasAccess" to true,
            "error" to null,
        )
    }

    private fun whitelistFile() = File(context.filesDir, "clean_whitelist.txt")

    private fun getWhitelist(): List<String> {
        val file = whitelistFile()
        return if (file.exists()) file.readLines().filter { it.isNotBlank() } else emptyList()
    }

    private fun setWhitelist(paths: List<String>): Boolean {
        whitelistFile().writeText(
            paths.filter { it.isNotBlank() }.distinct().joinToString("\n")
        )
        return true
    }

    private fun isWhitelisted(path: String): Boolean = getWhitelist().any { path.startsWith(it) }

    /** Vrai uniquement pour les dossiers publics autorisés, jamais /data ni /cache système. */
    private fun isAllowedPublicPath(path: String): Boolean {
        val canonical = try { File(path).canonicalPath } catch (e: Exception) { return false }
        if (isWhitelisted(canonical)) return false
        return publicRoots().any { root ->
            val base = try { root.canonicalPath } catch (e: Exception) { return@any false }
            canonical == base || canonical.startsWith(base + File.separator)
        }
    }

    private fun allowedPublicFile(path: String): File? {
        if (!isAllowedPublicPath(path)) return null
        val file = File(path)
        return if (file.exists() && file.isFile) file else null
    }

    private fun deletePaths(paths: List<String>): Map<String, Any?> {
        if (!hasStorageAccess()) {
            return mapOf("freed" to 0L, "count" to 0, "skipped" to paths.size, "error" to storageAccessMessage)
        }
        var freed = 0L
        var count = 0
        var skipped = 0
        for (raw in paths) {
            val file = allowedPublicFile(raw)
            if (file == null) {
                skipped++
                continue
            }
            val size = file.length()
            if (file.delete()) {
                freed += size
                count++
                appendLog("SUPPRESSION", "${file.name} (${formatBytes(size)})")
            } else {
                skipped++
            }
        }
        return mapOf(
            "freed" to freed,
            "count" to count,
            "skipped" to skipped,
            "error" to null,
        )
    }

    private fun quarantineDir(): File {
        val dir = File(context.filesDir, "quarantine")
        if (!dir.exists()) dir.mkdirs()
        return dir
    }

    private fun quarantineFile(path: String): Map<String, Any?> {
        if (!hasStorageAccess()) return mapOf("ok" to false, "error" to storageAccessMessage)
        val source = allowedPublicFile(path)
            ?: return mapOf(
                "ok" to false,
                "error" to "Chemin refusé : hors des dossiers publics autorisés ou présent dans la whitelist.",
            )
        val target = File(quarantineDir(), "${System.currentTimeMillis()}_${source.name}")
        val origin = File(target.absolutePath + ".origin")
        return try {
            origin.writeText(source.absolutePath)
            if (source.renameTo(target)) {
                appendLog("QUARANTAINE", source.name)
                mapOf("ok" to true, "error" to null)
            } else {
                origin.delete()
                mapOf("ok" to false, "error" to "Déplacement impossible : fichier verrouillé ou stockage différent.")
            }
        } catch (e: Exception) {
            origin.delete()
            mapOf("ok" to false, "error" to (e.message ?: "Mise en quarantaine impossible."))
        }
    }

    private fun restoreQuarantine(name: String): Map<String, Any?> {
        val safeName = File(name).name
        if (safeName != name || safeName.isEmpty()) {
            return mapOf("ok" to false, "error" to "Nom de fichier invalide.")
        }
        val stored = File(quarantineDir(), safeName)
        val originFile = File(stored.absolutePath + ".origin")
        if (!stored.exists() || !originFile.exists()) {
            return mapOf("ok" to false, "error" to "Fichier en quarantaine introuvable.")
        }
        return try {
            val originalPath = originFile.readText().trim()
            if (!isAllowedPublicPath(originalPath)) {
                return mapOf("ok" to false, "error" to "Chemin d'origine refusé (hors dossiers publics autorisés).")
            }
            val original = File(originalPath)
            original.parentFile?.mkdirs()
            if (stored.renameTo(original)) {
                originFile.delete()
                appendLog("RESTAURATION", original.name)
                mapOf("ok" to true, "error" to null)
            } else {
                mapOf("ok" to false, "error" to "Restauration impossible : fichier déjà présent ou emplacement inaccessible.")
            }
        } catch (e: Exception) {
            mapOf("ok" to false, "error" to (e.message ?: "Restauration impossible."))
        }
    }

    private fun getQuarantine(): List<String> {
        val dir = File(context.filesDir, "quarantine")
        return if (!dir.exists()) emptyList()
        else dir.listFiles { f -> f.isFile && !f.name.endsWith(".origin") }
            ?.map { it.name }?.sorted() ?: emptyList()
    }

    /**
     * Contenu réel de la corbeille applicative. Android n'a pas de corbeille
     * globale : seuls les éléments de filesDir/quarantine sont listés ici.
     * Aucune valeur n'est estimée : taille et date viennent du fichier lui-même.
     */
    private fun listTrash(): List<Map<String, Any?>> {
        val dir = File(context.filesDir, "quarantine")
        if (!dir.exists()) return emptyList()
        val files = dir.listFiles { f -> f.isFile && !f.name.endsWith(".origin") }
            ?: return emptyList()
        return files.sortedBy { it.name }.map { file ->
            val originFile = File(file.absolutePath + ".origin")
            val origin = try {
                if (originFile.exists()) originFile.readText().trim() else ""
            } catch (_: Exception) {
                ""
            }
            mapOf<String, Any?>(
                "name" to file.name,
                "size" to file.length(),
                "origin" to origin,
                "storedAtMs" to file.lastModified(),
            )
        }
    }

    /**
     * Vidage explicite de la quarantaine locale uniquement. N'est appelé qu'après
     * résumé exact et confirmation dans l'interface. Aucun fichier extérieur à
     * filesDir/quarantine n'est concerné, en particulier aucun document SAF.
     */
    private fun emptyTrash(): Map<String, Any?> {
        val dir = File(context.filesDir, "quarantine")
        if (!dir.exists()) {
            return mapOf(
                "ok" to true, "count" to 0, "freedBytes" to 0L,
                "failed" to emptyList<Map<String, String>>(), "error" to null,
            )
        }
        val files = dir.listFiles { f -> f.isFile && !f.name.endsWith(".origin") }
            ?: return mapOf(
                "ok" to false, "count" to 0, "freedBytes" to 0L,
                "failed" to listOf(mapOf("name" to "", "reason" to "Lecture de la quarantaine impossible.")),
                "error" to "Lecture de la quarantaine impossible.",
            )
        var count = 0
        var freed = 0L
        val failed = mutableListOf<Map<String, String>>()
        for (file in files) {
            val size = file.length()
            val origin = File(file.absolutePath + ".origin")
            val removedFile = try {
                if (file.exists()) file.delete() else true
            } catch (_: Exception) {
                false
            }
            val removedOrigin = try {
                if (!origin.exists() || origin.delete()) true else false
            } catch (_: Exception) {
                false
            }
            if (removedFile && removedOrigin) {
                count++
                freed += size
                appendLog("VIDAGE CORBEILLE", "${file.name} (${formatBytes(size)})")
            } else {
                failed.add(
                    mapOf("name" to file.name, "reason" to "Suppression refusée par Android."),
                )
            }
        }
        return mapOf(
            "ok" to failed.isEmpty(),
            "count" to count,
            "freedBytes" to freed,
            "failed" to failed,
            "error" to null,
        )
    }

    private fun escape(value: String): String =
        value.replace("\\", "\\\\").replace("\"", "\\\"")

    private fun exportLog(format: String): String {
        // Lecture en flux : le journal peut grandir, on ne le charge pas d'un coup.
        val lines = mutableListOf<String>()
        if (logFile.exists()) {
            logFile.forEachLine { line -> if (line.isNotBlank()) lines.add(line) }
        }
        return when (format.lowercase(Locale.getDefault())) {
            "json" -> lines.joinToString(prefix = "[", postfix = "]") { raw ->
                val parts = raw.split("|", limit = 3)
                val t = escape(parts.getOrElse(0) { "" })
                val a = escape(parts.getOrElse(1) { "" })
                val d = escape(parts.getOrElse(2) { "" })
                "{\"time\":\"$t\",\"action\":\"$a\",\"detail\":\"$d\"}"
            }
            "csv" -> buildString {
                append("horodatage;action;detail\n")
                lines.forEach { raw ->
                    val parts = raw.split("|", limit = 3)
                    append(parts.joinToString(";") { "\"${escape(it)}\"" }).append('\n')
                }
            }
            else -> lines.joinToString("\n")
        }
    }

    private fun recordVersion(version: String) {
        if (version.isEmpty()) return
        try {
            val lines = if (versionHistoryFile.exists()) versionHistoryFile.readLines() else emptyList()
            val lastVersion = lines.lastOrNull()?.substringAfterLast("|", "") ?: ""
            if (lastVersion == version) return
            versionHistoryFile.appendText("${dateFormat.format(Date())}|$version\n")
        } catch (_: Exception) {
        }
    }

    private fun getVersionHistory(): List<String> {
        return try {
            if (!versionHistoryFile.exists()) emptyList()
            else versionHistoryFile.readLines().filter { it.contains("|") }.takeLast(50).reversed()
        } catch (_: Exception) {
            emptyList()
        }
    }

    companion object {
        const val CHANNEL_ID = "youssef_tuto14_updates"

        // Canal de progression distinct : aucun canal existant n'est écrasé.
        private const val TOOLS_PROGRESS_CHANNEL = "com.youssef.tuto14/tools-progress"

        // Hachage par blocs de 8 Mo, jamais un fichier entier en mémoire.
        private const val HASH_CHUNK_BYTES = 8 * 1024 * 1024
        private const val PROGRESS_THROTTLE_MS = 120L

        // Limites explicites : temps de réponse borné, pas de blocage du canal.
        private const val MIN_DUPLICATE_BYTES = 4096L
        private const val MAX_DUPLICATE_BYTES = 64L * 1024 * 1024
        private const val MIN_LARGE_BYTES = 25L * 1024 * 1024
        private const val LARGE_FILE_AGE_DAYS = 180L
        private const val MAX_FILES_SCANNED = 4000
        private const val MAX_DUPLICATE_GROUPS = 40
        private const val MAX_LARGE_FILES = 60
        private const val MAX_PATHS_PER_GROUP = 12

        // Observations processus : fenêtre bornée et charge utile limitée.
        private const val RECENT_WINDOW_MS = 12L * 60 * 60 * 1000
        private const val MAX_RECENT_APPS = 80
        private const val MAX_VISIBLE_PROCESSES = 120
    }
}
