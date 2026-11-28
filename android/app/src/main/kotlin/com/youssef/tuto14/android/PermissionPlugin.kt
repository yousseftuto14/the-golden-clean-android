package com.youssef.tuto14.android

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.usb.UsbManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import android.provider.DocumentsContract
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.util.ArrayDeque
import java.util.Locale

/**
 * Lecture des états d'autorisation réels et ouverture des réglages système.
 *
 * Canal dédié inchangé : aucun canal existant (stats / settings / lansync) n'est
 * modifié ou écrasé. Ce plugin ne demande jamais d'autorisation : il lit
 * l'état données par Android et ouvre uniquement des écrans de réglages sur
 * action explicite de l'utilisateur.
 *
 * L'analyse amovible utilise SAF (ACTION_OPEN_DOCUMENT_TREE) : Android ne
 * permet pas d'énumérer silencieusement les clés USB. L'utilisateur choisit
 * lui-même un dossier ; l'analyse est en lecture seule, par tronces, avec
 * progression et annulation réelles.
 */
class PermissionPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener,
    PluginRegistry.RequestPermissionsResultListener {

    companion object {
        private const val CHANNEL = "com.youssef.tuto14/permissions"
        private const val GRANTED = "granted"
        private const val DENIED = "denied"
        private const val NOT_APPLICABLE = "not_applicable"
        private const val REQUEST_PICK_REMOVABLE_TREE = 3201
        private const val REQUEST_PICK_PHOTO = 3202
        private const val REQUEST_PICK_REMOVABLE_DEST = 3203
        private const val REQUEST_NOTIFICATIONS = 2001

        // Whitelist stricte : seuls ces résidus sont candidats, jamais les
        // photos, vidéos ou documents personnels de l'utilisateur.
        private val ALLOWED_SUFFIXES = listOf(
            ".tmp", ".temp", ".part", ".crdownload", "thumbs.db", ".ds_store", ".apk",
        )
        private const val MAX_FILES = 2000
        private const val MAX_DEPTH = 6
        private const val MAX_SIZE_BYTES = 2L * 1024 * 1024 * 1024

        // Classe d'interface USB « stockage de masse » (USB Mass Storage).
        private const val MASS_STORAGE_CLASS = 0x08
        private const val MAX_COPY_FILES = 200
        private const val COPY_BUFFER_BYTES = 64 * 1024
    }

    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingTreeResult: MethodChannel.Result? = null
    private var pendingPhotoResult: MethodChannel.Result? = null
    private var pendingNotificationResult: MethodChannel.Result? = null
    private var pendingCopyResult: MethodChannel.Result? = null
    private var pendingCopySources: List<String> = emptyList()
    private val photoExecutor = Executors.newSingleThreadExecutor()
    private val copyExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private data class PendingDoc(
        val id: String,
        val depth: Int,
        val name: String,
        val mime: String,
        val size: Long,
    )

    private var scanTree: Uri? = null
    private var scanQueue: ArrayDeque<PendingDoc> = ArrayDeque()
    private var scanResults: MutableList<Map<String, Any>> = mutableListOf()
    private var scanScanned = 0
    private var scanSkipped = 0
    private var scanDone = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        photoExecutor.shutdown()
        copyExecutor.shutdown()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addActivityResultListener(this)
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        onDetachedFromActivity()
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding = null
        pendingTreeResult?.error("CANCELLED", "Sélection interrompue.", null)
        pendingTreeResult = null
        pendingPhotoResult?.error("CANCELLED", "Sélection de photo interrompue.", null)
        pendingPhotoResult = null
        pendingNotificationResult?.success(false)
        pendingNotificationResult = null
        pendingCopyResult?.error("CANCELLED", "Copie interrompue.", null)
        pendingCopyResult = null
        pendingCopySources = emptyList()
        resetScan()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPermissionStatuses" -> result.success(statuses())
            "getUsbOtgStatus" -> result.success(usbOtgStatus())
            "requestNotifications" -> requestNotifications(result)
            "openPermissionSettings" -> result.success(
                openSettings(call.argument<String>("kind"))
            )
            "pickRemovableTree" -> pickRemovableTree(result)
            "pickPhotoBackground" -> pickPhotoBackground(result)
            "scanRemovableTree" -> result.success(
                scanRemovableChunk(
                    call.argument<String>("uri"),
                    call.argument<Int>("offset") ?: 0,
                    call.argument<Int>("limit") ?: 60,
                )
            )
            "cancelRemovableScan" -> {
                resetScan()
                result.success(true)
            }
            "deleteRemovableDocuments" -> result.success(
                deleteRemovable(call.argument<List<String>>("uris") ?: emptyList())
            )
            "copyRemovableDocuments" -> copyRemovableDocuments(
                call.argument<List<String>>("uris") ?: emptyList(),
                result,
            )
            else -> result.notImplemented()
        }
    }

    /** Demande explicite et unique : jamais au lancement de l'application. */
    private fun requestNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33) {
            result.success(true)
            return
        }
        if (ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        val activity = activityBinding?.activity
        if (activity == null) {
            result.error("NO_ACTIVITY", "Demande impossible sans activité.", null)
            return
        }
        pendingNotificationResult = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQUEST_NOTIFICATIONS,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_NOTIFICATIONS) return false
        val pending = pendingNotificationResult ?: return true
        pendingNotificationResult = null
        pending.success(
            grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        )
        return true
    }

    /**
     * Détection honnête de l'hôte USB/OTG. `getDeviceList()` ne demande aucune
     * autorisation : l'énumération des classes d'interface suffit à distinguer
     * un stockage de masse. Aucun accès au contenu n'est tenté ici : SAF reste
     * obligatoire pour lire ou modifier des fichiers.
     */
    private fun usbOtgStatus(): Map<String, Any?> = try {
        val host = context.packageManager
            .hasSystemFeature(PackageManager.FEATURE_USB_HOST)
        val usb = context.getSystemService(Context.USB_SERVICE) as? UsbManager
        val devices = usb?.deviceList?.values?.toList() ?: emptyList()
        val massStorage = devices.any { device ->
            (0 until device.interfaceCount).any { index ->
                device.getInterface(index).interfaceClass == MASS_STORAGE_CLASS
            }
        }
        val message = when {
            !host -> "Cet appareil n'expose pas l'hôte USB (OTG) : aucun OTG détectable."
            devices.isEmpty() -> "Aucun OTG connecté."
            massStorage -> "OTG détecté : ${devices.size} périphérique(s), dont un stockage de masse."
            else -> "${devices.size} périphérique(s) USB connecté(s), aucun classé stockage de masse."
        }
        mapOf(
            "supported" to host,
            "connected" to devices.isNotEmpty(),
            "massStorage" to massStorage,
            "count" to devices.size,
            "message" to message,
        )
    } catch (e: Exception) {
        mapOf(
            "supported" to false,
            "connected" to false,
            "massStorage" to false,
            "count" to 0,
            "message" to "Détection USB indisponible : ${e.message ?: "erreur inconnue"}.",
        )
    }

    private fun state(granted: Boolean): String = if (granted) GRANTED else DENIED

    private fun statuses(): Map<String, Any?> {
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

        return mapOf<String, Any? >(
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

    // ---------- SAF : choix d'un arbre amovible ----------

    private fun pickRemovableTree(result: MethodChannel.Result) {
        if (pendingTreeResult != null) {
            result.error("BUSY", "Une sélection est déjà en cours.", null)
            return
        }
        val activity = activityBinding?.activity
        if (activity == null) {
            result.error(
                "NO_ACTIVITY",
                "Android ne permet pas d'ouvrir le sélecteur sans activité.",
                null,
            )
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
        }
        pendingTreeResult = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQUEST_PICK_REMOVABLE_TREE)
        } catch (e: Exception) {
            pendingTreeResult = null
            result.error(
                "PICK_FAILED",
                e.message ?: "Sélecteur SAF indisponible.",
                null,
            )
        }
    }

    /** Fond photo : SAF en lecture seule, copie locale, aucun envoi réseau. */
    private fun pickPhotoBackground(result: MethodChannel.Result) {
        if (pendingPhotoResult != null) {
            result.error("BUSY", "Une sélection de photo est déjà en cours.", null)
            return
        }
        val activity = activityBinding?.activity
        if (activity == null) {
            result.error("NO_ACTIVITY", "Sélecteur impossible sans activité.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            type = "image/*"
            addCategory(Intent.CATEGORY_OPENABLE)
            flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
        }
        pendingPhotoResult = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQUEST_PICK_PHOTO)
        } catch (e: Exception) {
            pendingPhotoResult = null
            result.error("PICK_FAILED", e.message ?: "Sélecteur photo indisponible.", null)
        }
    }

    /** Copie bornée dans filesDir : Image.file reçoit un vrai chemin local. */
    private fun copyPhotoToInternal(uri: Uri): String? {
        try {
            context.contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION,
            )
        } catch (_: SecurityException) {
            // Le droit persistant n'est pas accordé par tous les fournisseurs :
            // la copie en cours reste possible et suffit pour l'affichage.
        }
        val destination = File(context.filesDir, "photo_background_${System.currentTimeMillis()}.img")
        context.contentResolver.openInputStream(uri)?.use { input ->
            FileOutputStream(destination).use { output ->
                input.copyTo(output, 64 * 1024)
            }
        } ?: return null
        context.filesDir.listFiles { file ->
            file.name.startsWith("photo_background_") && file.name != destination.name
        }?.forEach { it.delete() }
        return destination.absolutePath
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQUEST_PICK_PHOTO) {
            val pending = pendingPhotoResult ?: return true
            pendingPhotoResult = null
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                pending.success(null)
                return true
            }
            val uri = data.data!!
            photoExecutor.execute {
                val path = try {
                    copyPhotoToInternal(uri)
                } catch (e: Exception) {
                    null
                }
                pending.success(path)
            }
            return true
        }
        if (requestCode == REQUEST_PICK_REMOVABLE_DEST) {
            val pending = pendingCopyResult ?: return true
            pendingCopyResult = null
            val sources = pendingCopySources
            pendingCopySources = emptyList()
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                mainHandler.post { pending.success(mapOf("count" to 0, "bytes" to 0, "failed" to 0, "cancelled" to true, "error" to null)) }
                return true
            }
            val tree = data.data!!
            copyExecutor.execute {
                val outcome = try {
                    copyToTree(tree, sources)
                } catch (e: Exception) {
                    mapOf<String, Any?>(
                        "count" to 0,
                        "bytes" to 0,
                        "failed" to sources.size,
                        "cancelled" to false,
                        "error" to (e.message ?: "Copie impossible."),
                    )
                }
                mainHandler.post { pending.success(outcome) }
            }
            return true
        }
        if (requestCode != REQUEST_PICK_REMOVABLE_TREE) return false
        val pending = pendingTreeResult ?: return true
        pendingTreeResult = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            pending.success(null)
            return true
        }
        val uri = data.data!!
        val mask = Intent.FLAG_GRANT_READ_URI_PERMISSION or
            Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        val persisted = try {
            context.contentResolver.takePersistableUriPermission(
                uri,
                data.flags and mask,
            )
            true
        } catch (_: Exception) {
            false
        }
        resetScan()
        pending.success(
            mapOf<String, Any? >(
                "uri" to uri.toString(),
                "name" to (displayName(uri) ?: uri.lastPathSegment.orEmpty()),
                "persisted" to persisted,
            )
        )
        return true
    }

    /** Copie SAF : l'utilisateur choisit le dossier de destination lui-même.
     *  Aucun chemin n'est deviné, aucune source n'est modifiée, aucun fichier
     *  n'est supprimé. Les octets sont comptés réellement pendant la copie.
     */
    private fun copyRemovableDocuments(uris: List<String>, result: MethodChannel.Result) {
        if (pendingCopyResult != null) {
            result.error("BUSY", "Une copie est déjà en cours.", null)
            return
        }
        val sources = uris.map { it.trim() }.filter { it.isNotEmpty() }.distinct().take(MAX_COPY_FILES)
        if (sources.isEmpty()) {
            result.error("EMPTY", "Sélectionne au moins un fichier à transférer.", null)
            return
        }
        val activity = activityBinding?.activity
        if (activity == null) {
            result.error("NO_ACTIVITY", "Le sélecteur SAF nécessite une activité.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
        }
        pendingCopyResult = result
        pendingCopySources = sources
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQUEST_PICK_REMOVABLE_DEST)
        } catch (e: Exception) {
            pendingCopyResult = null
            pendingCopySources = emptyList()
            result.error("PICK_FAILED", e.message ?: "Sélecteur SAF indisponible.", null)
        }
    }

    private fun copyToTree(treeUri: Uri, sources: List<String>): Map<String, Any?> {
        val resolver = context.contentResolver
        var copied = 0
        var bytes = 0L
        val failed = mutableListOf<String>()
        for (raw in sources) {
            val source = try {
                Uri.parse(raw)
            } catch (_: Exception) {
                failed.add(raw)
                continue
            }
            try {
                val name = displayName(source) ?: source.lastPathSegment ?: "fichier_$copied"
                val mime = resolver.getType(source) ?: "application/octet-stream"
                val target = DocumentsContract.createDocument(resolver, treeUri, mime, name)
                    ?: throw IllegalStateException("Création SAF refusée.")
                val input = resolver.openInputStream(source)
                    ?: throw IllegalStateException("Flux source indisponible.")
                input.use { stream ->
                    val output = resolver.openOutputStream(target)
                        ?: throw IllegalStateException("Flux destination indisponible.")
                    output.use { sink ->
                        val buffer = ByteArray(COPY_BUFFER_BYTES)
                        while (true) {
                            val read = stream.read(buffer)
                            if (read <= 0) break
                            sink.write(buffer, 0, read)
                            bytes += read
                        }
                        sink.flush()
                    }
                }
                copied++
            } catch (e: Exception) {
                android.util.Log.d("PermissionPlugin", "Copie SAF impossible: ${e.message}")
                failed.add(raw)
            }
        }
        return mapOf(
            "count" to copied,
            "bytes" to bytes,
            "failed" to failed.size,
            "error" to null,
        )
    }

    private fun displayName(uri: Uri): String? {
        val projection = arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
        return try {
            context.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(
                        DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    )
                    if (index >= 0) cursor.getString(index) else null
                } else {
                    null
                }
            }
        } catch (_: Exception) {
            null
        }
    }

    // ---------- Analyse en lecture seule, par tronces ----------

    private fun resetScan() {
        scanTree = null
        scanQueue = ArrayDeque()
        scanResults = mutableListOf()
        scanScanned = 0
        scanSkipped = 0
        scanDone = false
    }

    private fun scanRemovableChunk(rawUri: String?, offset: Int, limit: Int): Map<String, Any?> {
        if (rawUri.isNullOrBlank()) {
            return mapOf<String, Any? >(
                "error" to "Aucun dossier amovible sélectionné.",
                "items" to emptyList<Map<String, Any>>(),
                "scanned" to 0,
                "skipped" to 0,
                "done" to true,
                "truncated" to false,
            )
        }
        val uri = try {
            Uri.parse(rawUri)
        } catch (e: Exception) {
            return mapOf<String, Any? >(
                "error" to "URI SAF invalide : ${e.message}",
                "items" to emptyList<Map<String, Any>>(),
                "scanned" to 0,
                "skipped" to 0,
                "done" to true,
                "truncated" to false,
            )
        }
        if (scanTree?.toString() != rawUri || offset == 0) {
            resetScan()
            scanTree = uri
            try {
                scanQueue.add(
                    PendingDoc(
                        DocumentsContract.getTreeDocumentId(uri),
                        0,
                        "",
                        DocumentsContract.Document.MIME_TYPE_DIR,
                        0L,
                    )
                )
            } catch (e: Exception) {
                return mapOf<String, Any? >(
                    "error" to "Dossier SAF illisible : ${e.message}",
                    "items" to emptyList<Map<String, Any>>(),
                    "scanned" to 0,
                    "skipped" to 0,
                    "done" to true,
                    "truncated" to false,
                )
            }
        }

        val chunkSize = limit.coerceIn(10, 100)
        val page = mutableListOf<Map<String, Any>>()
        try {
            val projection = arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE,
                DocumentsContract.Document.COLUMN_SIZE,
            )
            var operations = 0
            // Chaque document est mis en file : une tronce qui se remplit ne
            // perd jamais les enfants restants d'un dossier.
            while (scanQueue.isNotEmpty() &&
                page.size < chunkSize &&
                scanResults.size < MAX_FILES &&
                operations < 1200
            ) {
                val doc = scanQueue.removeFirst()
                operations++
                if (doc.mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                    if (doc.depth >= MAX_DEPTH) continue
                    val childrenUri = DocumentsContract
                        .buildChildDocumentsUriUsingTree(uri, doc.id)
                    val cursor = context.contentResolver.query(
                        childrenUri,
                        projection,
                        null,
                        null,
                        null,
                    ) ?: run {
                        scanSkipped++
                        continue
                    }
                    cursor.use { c ->
                        while (c.moveToNext()) {
                            val id = c.getString(c.getColumnIndexOrThrow(projection[0]))
                            val name = c.getString(c.getColumnIndexOrThrow(projection[1])) ?: id
                            val mime = c.getString(c.getColumnIndexOrThrow(projection[2]))
                                ?: "application/octet-stream"
                            val sizeIndex = c.getColumnIndex(projection[3])
                            val size = if (sizeIndex >= 0 && !c.isNull(sizeIndex)) {
                                c.getLong(sizeIndex)
                            } else {
                                0L
                            }
                            scanQueue.add(
                                PendingDoc(id, doc.depth + 1, name, mime, size)
                            )
                        }
                    }
                    continue
                }
                scanScanned++
                val lower = doc.name.lowercase(Locale.ROOT)
                if (!ALLOWED_SUFFIXES.any { lower.endsWith(it) }) continue
                if (doc.size > MAX_SIZE_BYTES) {
                    scanSkipped++
                    continue
                }
                val documentUri = DocumentsContract
                    .buildDocumentUriUsingTree(uri, doc.id)
                    .toString()
                page.add(
                    mapOf(
                        "uri" to documentUri,
                        "name" to doc.name,
                        "size" to doc.size,
                        "mime" to doc.mime,
                        "depth" to doc.depth,
                    )
                )
            }
        } catch (e: SecurityException) {
            scanDone = true
            return mapOf<String, Any? >(
                "error" to "Accès SAF refusé : ${e.message}",
                "items" to page,
                "scanned" to scanScanned,
                "skipped" to scanSkipped,
                "done" to true,
                "truncated" to false,
            )
        } catch (e: Exception) {
            scanDone = true
            return mapOf<String, Any? >(
                "error" to "Lecture SAF impossible : ${e.message}",
                "items" to page,
                "scanned" to scanScanned,
                "skipped" to scanSkipped,
                "done" to true,
                "truncated" to false,
            )
        }
        scanResults.addAll(page)
        scanDone = scanQueue.isEmpty() || scanResults.size >= MAX_FILES
        return mapOf<String, Any? >(
            "error" to null,
            "items" to page,
            "scanned" to scanScanned,
            "skipped" to scanSkipped,
            "done" to scanDone,
            "truncated" to (scanResults.size >= MAX_FILES && scanQueue.isNotEmpty()),
        )
    }

    // ---------- Suppression explicite via DocumentsContract ----------

    private fun deleteRemovable(uris: List<String>): Map<String, Any?> {
        val tree = scanTree
        if (tree == null) {
            return mapOf<String, Any? >(
                "count" to 0,
                "freedBytes" to 0L,
                "skipped" to uris.size,
                "failed" to listOf(
                    mapOf("uri" to "", "reason" to "Aucun dossier analysé dans cette session."),
                ),
                "trashed" to 0,
                "deleted" to 0,
                "error" to "Aucune suppression effectuée.",
            )
        }
        var count = 0
        var freed = 0L
        var skipped = 0
        var trashed = 0
        var deleted = 0
        val failed = mutableListOf<Map<String, String>>()
        for (raw in uris) {
            val uri = try {
                Uri.parse(raw)
            } catch (_: Exception) {
                skipped++
                failed.add(mapOf("uri" to raw, "reason" to "URI invalide."))
                continue
            }
            // Un document ne peut être supprimé que s'il appartient à l'arbre
            // choisi par l'utilisateur : aucune suppression hors SAF.
            // Préfixe strict : un document d'un autre arbre partageant le
            // même début d'URI ne peut pas être supprimé.
            if (!uri.toString().startsWith(tree.toString() + "/") ||
                !DocumentsContract.isDocumentUri(context, uri)
            ) {
                skipped++
                failed.add(mapOf("uri" to raw, "reason" to "Hors du dossier choisi."))
                continue
            }
            val size = try {
                context.contentResolver.query(
                    uri,
                    arrayOf(DocumentsContract.Document.COLUMN_SIZE),
                    null,
                    null,
                    null,
                )?.use { c ->
                    if (c.moveToFirst()) {
                        val i = c.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
                        if (i >= 0 && !c.isNull(i)) c.getLong(i) else 0L
                    } else {
                        0L
                    }
                } ?: 0L
            } catch (_: Exception) {
                0L
            }
            var done = false
            var method = ""
            val resolver = context.contentResolver
            // Corbeille SAF quand le fournisseur la prend en charge. La
            // méthode DocumentsContract est appelée par protocole afin de
            // rester compatible avec toutes les versions compilées.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                done = try {
                    resolver.call(uri, "android:trashDocument", null, null) != null
                } catch (_: Exception) {
                    false
                }
                if (done) method = "trash"
            }
            if (!done) {
                done = try {
                    DocumentsContract.deleteDocument(resolver, uri)
                } catch (_: Exception) {
                    false
                }
                if (done) method = "delete"
            }
            if (done) {
                count++
                freed += size
                if (method == "trash") trashed++ else deleted++
            } else {
                skipped++
                failed.add(
                    mapOf(
                        "uri" to raw,
                        "reason" to "Corbeille et suppression refusées par Android.",
                    )
                )
            }
        }
        return mapOf<String, Any? >(
            "count" to count,
            "freedBytes" to freed,
            "skipped" to skipped,
            "failed" to failed,
            "trashed" to trashed,
            "deleted" to deleted,
            "error" to null,
        )
    }
}
