package com.youssef.tuto14.android

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.TrafficStats
import android.os.BatteryManager
import android.os.StatFs
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class DeviceStatsPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private val executor = Executors.newSingleThreadExecutor()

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
            "cleanCaches" -> result.success(cleanCaches())
            "getAppInfo" -> result.success(getAppInfo())
            "installApk" -> result.success(installApk(call.argument<String>("path")))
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
            val battery = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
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

    private fun deleteDirectory(dir: File?): Long {
        if (dir == null || !dir.exists()) return 0L
        var freed = 0L
        dir.listFiles()?.forEach { child ->
            freed += if (child.isDirectory) {
                deleteDirectory(child)
            } else {
                val size = child.length()
                if (child.delete()) size else 0L
            }
        }
        return freed
    }

    private fun cleanCaches(): Long {
        val dirs = listOf(context.cacheDir, context.codeCacheDir, context.externalCacheDir)
        return dirs.fold(0L) { total, dir -> total + deleteDirectory(dir) }
    }

    private fun installApk(path: String?): Boolean {
        if (path.isNullOrEmpty()) return false
        val file = File(path)
        if (!file.exists()) return false
        return try {
            val uri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                file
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
}
