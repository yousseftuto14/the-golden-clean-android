package com.youssef.tuto14.android

import android.app.ActivityManager
import android.app.DownloadManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.TrafficStats
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class DeviceStatsPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private val executor = Executors.newSingleThreadExecutor()
    private var lastScan: MutableMap<String, List<File>> = mutableMapOf()
    private val logFile: File
        get() = File(context.filesDir, "clean_log.txt")
    private val dateFormat = SimpleDateFormat("dd/MM HH:mm:ss", Locale.getDefault())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "com.youssef.tuto14/stats")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        executor.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStats" -> result.success(getStats())
            "getProcesses" -> result.success(getProcesses())
            "cleanCaches" -> result.success(cleanFiles(listOf("app_cache")).first)
            "scanCleanables" -> result.success(scanCleanables())
            "cleanSelected" -> {
                val ids = call.argument<List<String>>("ids") ?: emptyList()
                val pair = cleanFiles(ids)
                result.success(
                    mapOf(
                        "freedBytes" to pair.first,
                        "deletedFiles" to pair.second,
                        "entries" to recentEntries(ids, pair.first, pair.second),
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
                    call.argument<String>("title") ?: "Youssef Tuto14",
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
            else -> result.notImplemented()
        }
    }

    private fun getAppInfo(): Map<String, Any> {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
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

    private fun getProcesses(): List<Map<String, Any>> {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val running = am.runningAppProcesses ?: return emptyList()
        val result = mutableListOf<Map<String, Any>>()
        for (process in running) {
            val infos = am.getProcessMemoryInfo(intArrayOf(process.pid))
            val pssKb = infos?.firstOrNull()?.totalPss ?: 0
            val name = process.processName ?: "inconnu"
            result.add(
                mapOf(
                    "pid" to process.pid,
                    "name" to name,
                    "memoryMb" to pssKb / 1024.0,
                    "isSystem" to (name.startsWith("android.") || name.startsWith("com.android.")),
                )
            )
        }
        return result.sortedByDescending { it["memoryMb"] as Double }.take(40)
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
                "Cache de Youssef Tuto14",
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

    private fun cleanFiles(ids: List<String>): Pair<Long, Int> {
        if (lastScan.isEmpty()) scanCleanables()
        var freed = 0L
        var count = 0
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
            appendLog(id, "$categoryCount fichiers, ${categoryFreed / 1024} Ko libérés")
        }
        appendLog("NETTOYAGE", "Terminé : $count fichiers, ${freed / 1024} Ko libérés")
        return Pair(freed, count)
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
                        "Mises à jour Youssef Tuto14",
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

    companion object {
        const val CHANNEL_ID = "youssef_tuto14_updates"
    }
}
