package com.youssef.tuto14.android

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.util.ArrayDeque
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Arborescence SAF en lecture différée et quarantaine par déplacement réversible.
 *
 * Aucun identifiant existant n'est modifié : canal distinct préfixé
 * `com.youssef.tuto14/tree-browser`. Le dossier est choisi avec
 * ACTION_OPEN_DOCUMENT_TREE ; les autorisations persistables sont conservées par
 * Android. Les tailles affichées sont celles que le fournisseur SAF rapporte
 * réellement (COLUMN_SIZE), calculées sur un thread dédié et bornées.
 *
 * Ce plugin ne contient AUCUNE suppression : la seule action possible est
 * `moveDocument` vers un dossier de quarantaine visible dans l'arborescence
 * choisie, puis le retour vers le dossier parent d'origine. Android n'ayant pas
 * de corbeille globale, l'interface le dit explicitement.
 */
class TreeBrowserPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {

    companion object {
        const val CHANNEL = "com.youssef.tuto14/tree-browser"
        const val PROGRESS_CHANNEL = "com.youssef.tuto14/tree-browser-progress"

        private const val REQUEST_PICK_TREE = 3401
        private const val MAX_CHILDREN = 200
        private const val MAX_VISITED_DOCS = 1200
        private const val MAX_SCAN_DEPTH = 6
        private const val MAX_BUCKETS = 40
        private const val MAX_ACTIONS = 40
        private const val QUARANTINE_NAME = "The Golden Clean - Quarantine"
        private const val PROGRESS_STEP = 50
    }

    private data class Bucket(val id: String, val name: String) {
        var bytes: Long = 0L
        var files: Int = 0
    }

    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var progressChannel: EventChannel? = null
    private var progressSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val scanExecutor = Executors.newSingleThreadExecutor()
    private val cancelScan = AtomicBoolean(false)
    private var tree: Uri? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingPick: MethodChannel.Result? = null

    private val projection = arrayOf(
        DocumentsContract.Document.COLUMN_DOCUMENT_ID,
        DocumentsContract.Document.COLUMN_DISPLAY_NAME,
        DocumentsContract.Document.COLUMN_MIME_TYPE,
        DocumentsContract.Document.COLUMN_SIZE,
        DocumentsContract.Document.COLUMN_LAST_MODIFIED,
    )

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
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        progressChannel?.setStreamHandler(null)
        progressChannel = null
        progressSink = null
        scanExecutor.shutdown()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onDetachedFromActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        pendingPick?.error("CANCELLED", "Sélection SAF interrompue.", null)
        pendingPick = null
    }

    /** Progression réelle : nombre de documents SAF réellement examinés. */
    private fun emitProgress(done: Int, phase: String) {
        mainHandler.post {
            try {
                progressSink?.success(mapOf("phase" to phase, "done" to done))
            } catch (_: Exception) {
            }
        }
    }

    private fun safeCall(result: MethodChannel.Result, method: String, block: () -> Any?) {
        try {
            result.success(block())
        } catch (e: SecurityException) {
            result.error(
                "PERMISSION_DENIED",
                e.message ?: "Accès SAF refusé pendant $method.",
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

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickTree" -> pickTree(result)
            "listChildren" -> safeCall(result, "listChildren") {
                listChildren(call.argument<String>("uri"))
            }
            "scanSizes" -> scanSizes(
                result,
                call.argument<Int>("limit") ?: 20,
                call.argument<String>("folderUri"),
            )
            "cancelSizes" -> result.success(cancelScan.compareAndSet(false, true))
            "clearTree" -> {
                tree = null
                result.success(true)
            }
            "quarantineDocuments" -> safeCall(result, "quarantineDocuments") {
                quarantineDocuments(
                    call.argument<List<String>>("uris") ?: emptyList(),
                    call.argument<List<String>>("parents") ?: emptyList(),
                    call.argument<List<String>>("whitelist") ?: emptyList(),
                )
            }
            "restoreDocuments" -> safeCall(result, "restoreDocuments") {
                restoreDocuments(
                    call.argument<List<Map<*, *>>>("entries") ?: emptyList(),
                    call.argument<String>("quarantineUri") ?: "",
                )
            }
            else -> result.notImplemented()
        }
    }

    private fun pickTree(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("BUSY", "Une sélection SAF est déjà en cours.", null)
            return
        }
        val activity = activityBinding?.activity
        if (activity == null) {
            result.error("NO_ACTIVITY", "Android ne permet pas d'ouvrir SAF sans activité.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
        }
        pendingPick = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQUEST_PICK_TREE)
        } catch (e: Exception) {
            pendingPick = null
            result.error("PICK_FAILED", e.message ?: "Sélecteur SAF indisponible.", null)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK_TREE) return false
        val waiting = pendingPick ?: return true
        pendingPick = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            waiting.success(null)
            return true
        }
        val uri: Uri = data.data ?: run {
            waiting.success(null)
            return true
        }
        val mask = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        val persisted = try {
            context.contentResolver.takePersistableUriPermission(uri, data.flags and mask)
            true
        } catch (_: Exception) {
            false
        }
        tree = uri
        waiting.success(
            mapOf<String, Any?>(
                "uri" to uri.toString(),
                "name" to (displayName(uri) ?: uri.lastPathSegment.orEmpty()),
                "persisted" to persisted,
            )
        )
        return true
    }

    private fun root(): Uri = tree ?: throw IllegalStateException("Choisis d'abord un dossier SAF.")

    private fun isUnderTree(uri: Uri): Boolean {
        val root = tree?.toString() ?: return false
        val raw = uri.toString()
        return raw == root || raw.startsWith("$root/")
    }

    private fun parseDocument(raw: String): Uri? {
        if (raw.isEmpty()) return null
        return try {
            val uri = Uri.parse(raw)
            if (isUnderTree(uri)) uri else null
        } catch (_: Exception) {
            null
        }
    }

    private fun displayName(uri: Uri): String? = try {
        context.contentResolver.query(
            uri,
            arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                val index = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                if (index >= 0) cursor.getString(index) else null
            } else null
        }
    } catch (_: Exception) {
        null
    }

    private fun querySize(uri: Uri): Long = try {
        context.contentResolver.query(
            uri,
            arrayOf(DocumentsContract.Document.COLUMN_SIZE),
            null,
            null,
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                val index = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
                if (index >= 0 && !cursor.isNull(index)) cursor.getLong(index) else 0L
            } else 0L
        } ?: 0L
    } catch (_: Exception) {
        0L
    }

    /** Lecture différée d'un seul niveau : jamais un parcours récursif dans l'UI. */
    private fun listChildren(documentRaw: String?): Map<String, Any?> {
        val root = root()
        val documentId = if (documentRaw.isNullOrEmpty()) {
            DocumentsContract.getTreeDocumentId(root)
        } else {
            val document = parseDocument(documentRaw)
                ?: return errorResult("Ce dossier n'appartient pas au dossier choisi.")
            DocumentsContract.getDocumentId(document)
        }
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(root, documentId)
        val items = mutableListOf<Map<String, Any>>()
        var truncated = false
        try {
            context.contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
                while (cursor.moveToNext()) {
                    if (items.size >= MAX_CHILDREN) {
                        truncated = true
                        break
                    }
                    val id = cursor.getString(cursor.getColumnIndexOrThrow(projection[0])) ?: continue
                    val name = cursor.getString(cursor.getColumnIndexOrThrow(projection[1])) ?: id
                    val mime = cursor.getString(cursor.getColumnIndexOrThrow(projection[2]))
                        ?: "application/octet-stream"
                    val sizeIndex = cursor.getColumnIndex(projection[3])
                    val size = if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) {
                        cursor.getLong(sizeIndex)
                    } else 0L
                    val dateIndex = cursor.getColumnIndex(projection[4])
                    val modified = if (dateIndex >= 0 && !cursor.isNull(dateIndex)) {
                        cursor.getLong(dateIndex)
                    } else 0L
                    items.add(
                        mapOf(
                            "uri" to DocumentsContract.buildDocumentUriUsingTree(root, id).toString(),
                            "name" to name,
                            "isDir" to (mime == DocumentsContract.Document.MIME_TYPE_DIR),
                            "size" to size,
                            "modified" to modified,
                        )
                    )
                }
            } ?: return errorResult("Le fournisseur SAF n'a pas renvoyé ce dossier.")
        } catch (e: SecurityException) {
            return errorResult("Accès SAF refusé : ${e.message}")
        } catch (e: Exception) {
            return errorResult("Lecture SAF impossible : ${e.message}")
        }
        return mapOf<String, Any?>(
            "error" to null,
            "items" to items,
            "truncated" to truncated,
            "count" to items.size,
        )
    }

    /** Calcul borné, hors thread UI, avec progression et annulation réelles. */
    private fun scanSizes(
        result: MethodChannel.Result,
        limit: Int,
        folderRaw: String?,
    ) {
        cancelScan.set(false)
        scanExecutor.execute {
            val outcome = try {
                computeSizes(limit, folderRaw)
            } catch (e: SecurityException) {
                sizeError("Accès SAF refusé : ${e.message}")
            } catch (e: Exception) {
                sizeError("Calcul des tailles impossible : ${e.message}")
            }
            mainHandler.post { result.success(outcome) }
        }
    }

    private fun computeSizes(limit: Int, folderRaw: String?): Map<String, Any?> {
        val root = root()
        val folder = if (folderRaw.isNullOrEmpty()) {
            root
        } else {
            parseDocument(folderRaw)
                ?: throw IllegalArgumentException("Dossier SAF à mesurer invalide.")
        }
        val rootId = DocumentsContract.getDocumentId(folder)
        // File d'attente : identifiant SAF, profondeur, identifiant du dossier
        // de premier niveau auquel les octets sont attribués.
        val queue = ArrayDeque<Triple<String, Int, String>>()
        queue.add(Triple(rootId, 0, ""))
        val buckets = LinkedHashMap<String, Bucket>()
        var visited = 0
        var skipped = 0

        while (queue.isNotEmpty() && visited < MAX_VISITED_DOCS && !cancelScan.get()) {
            val (folderId, depth, topId) = queue.removeFirst()
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(root, folderId)
            try {
                context.contentResolver.query(children, projection, null, null, null)?.use { cursor ->
                    while (cursor.moveToNext() && visited < MAX_VISITED_DOCS && !cancelScan.get()) {
                        visited++
                        val id = cursor.getString(cursor.getColumnIndexOrThrow(projection[0])) ?: continue
                        val name = cursor.getString(cursor.getColumnIndexOrThrow(projection[1])) ?: id
                        val mime = cursor.getString(cursor.getColumnIndexOrThrow(projection[2]))
                            ?: "application/octet-stream"
                        val sizeIndex = cursor.getColumnIndex(projection[3])
                        val size = if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) {
                            cursor.getLong(sizeIndex).coerceAtLeast(0L)
                        } else 0L
                        val isDir = mime == DocumentsContract.Document.MIME_TYPE_DIR
                        val ownerId = if (depth == 0) id else topId
                        if (depth == 0) buckets.putIfAbsent(id, Bucket(id, name))
                        val bucket = buckets[ownerId]
                        if (bucket == null) {
                            skipped++
                            continue
                        }
                        if (isDir) {
                            if (depth + 1 < MAX_SCAN_DEPTH) {
                                queue.add(Triple(id, depth + 1, ownerId))
                            }
                        } else {
                            bucket.bytes += size
                            bucket.files++
                        }
                        if (visited % PROGRESS_STEP == 0) emitProgress(visited, "calcul des tailles")
                    }
                } ?: skipped++
            } catch (e: SecurityException) {
                skipped++
            } catch (e: Exception) {
                skipped++
            }
        }
        emitProgress(visited, "calcul des tailles")
        val top = buckets.values
            .filter { it.files > 0 || it.bytes > 0 }
            .sortedByDescending { it.bytes }
            .take(limit.coerceIn(5, MAX_BUCKETS))
            .map { bucket ->
                mapOf<String, Any?>(
                    "id" to bucket.id,
                    "name" to bucket.name,
                    "bytes" to bucket.bytes,
                    "files" to bucket.files,
                )
            }
        return mapOf<String, Any?>(
            "error" to null,
            "items" to top,
            "scanned" to visited,
            "skipped" to skipped,
            "truncated" to (visited >= MAX_VISITED_DOCS),
            "cancelled" to cancelScan.get(),
        )
    }

    /** Dossier de quarantaine visible dans l'arbre SAF choisi, créé à la demande. */
    private fun quarantineUri(): Uri {
        val root = root()
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(
            root,
            DocumentsContract.getTreeDocumentId(root),
        )
        context.contentResolver.query(
            children,
            arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE,
            ),
            null,
            null,
            null,
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                val name = cursor.getString(1) ?: continue
                val mime = cursor.getString(2) ?: continue
                if (name == QUARANTINE_NAME && mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                    val id = cursor.getString(0) ?: continue
                    return DocumentsContract.buildDocumentUriUsingTree(root, id)
                }
            }
        }
        return DocumentsContract.createDocument(
            context.contentResolver,
            root,
            DocumentsContract.Document.MIME_TYPE_DIR,
            QUARANTINE_NAME,
        ) ?: throw IllegalStateException(
            "Le fournisseur SAF refuse la création du dossier de quarantaine.",
        )
    }

    /** Unique action possible : déplacer, jamais supprimer. */
    private fun quarantineDocuments(
        uris: List<String>,
        parents: List<String>,
        whitelist: List<String>,
    ): Map<String, Any?> {
        val root = root()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
            return errorResult("Le déplacement SAF nécessite Android 7 ou supérieur.")
        }
        val destination = quarantineUri()
        val moved = mutableListOf<Map<String, Any>>()
        val failed = mutableListOf<Map<String, String>>()
        val protectedNames = whitelist.map { it.lowercase(Locale.ROOT) }
        var skipped = 0
        for (index in uris.indices.take(MAX_ACTIONS)) {
            val document = parseDocument(uris[index])
            val parent = parseDocument(parents.getOrElse(index) { "" })
            if (document == null || parent == null) {
                skipped++
                failed.add(mapOf("uri" to uris[index], "reason" to "URI hors du dossier choisi."))
                continue
            }
            val name = displayName(document) ?: document.lastPathSegment.orEmpty()
            val lowerName = name.lowercase(Locale.ROOT)
            val protected = protectedNames.any { entry ->
                entry == lowerName || entry.endsWith("/$lowerName")
            }
            if (protected) {
                skipped++
                failed.add(mapOf("uri" to uris[index], "reason" to "Chemin protégé par la whitelist."))
                continue
            }
            val size = querySize(document)
            val result = try {
                DocumentsContract.moveDocument(context.contentResolver, document, parent, destination)
            } catch (_: Exception) {
                null
            }
            if (result == null) {
                failed.add(
                    mapOf("uri" to uris[index], "reason" to "Déplacement refusé par le fournisseur SAF."),
                )
            } else {
                moved.add(
                    mapOf(
                        "uri" to result.toString(),
                        "parentUri" to parent.toString(),
                        "name" to name,
                        "size" to size,
                    )
                )
            }
        }
        return mapOf<String, Any?>(
            "error" to null,
            "moved" to moved,
            "skipped" to skipped,
            "failed" to failed,
            "quarantineUri" to destination.toString(),
            "rootUri" to root.toString(),
        )
    }

    /** Retour au dossier parent enregistré : aucune suppression non plus ici. */
    private fun restoreDocuments(entries: List<Map<*, *>>, quarantineRaw: String): Map<String, Any?> {
        root()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
            return errorResult("Le déplacement SAF nécessite Android 7 ou supérieur.")
        }
        val quarantine = parseDocument(quarantineRaw)
            ?: return errorResult("Dossier de quarantaine invalide.")
        val restored = mutableListOf<String>()
        val failed = mutableListOf<Map<String, String>>()
        for (entry in entries.take(MAX_ACTIONS)) {
            val document = parseDocument(entry["uri"]?.toString().orEmpty())
            val parent = parseDocument(entry["parentUri"]?.toString().orEmpty())
            if (document == null || parent == null) {
                failed.add(mapOf("uri" to "", "reason" to "URI de restauration invalide."))
                continue
            }
            val done = try {
                DocumentsContract.moveDocument(context.contentResolver, document, quarantine, parent) != null
            } catch (_: Exception) {
                false
            }
            if (done) restored.add(document.toString())
            else failed.add(mapOf("uri" to document.toString(), "reason" to "Retour au dossier d'origine refusé."))
        }
        return mapOf<String, Any?>(
            "error" to null,
            "count" to restored.size,
            "restored" to restored,
            "failed" to failed,
        )
    }

    private fun errorResult(message: String): Map<String, Any?> = mapOf<String, Any?>(
        "error" to message,
        "items" to emptyList<Map<String, Any>>(),
        "moved" to emptyList<Map<String, Any>>(),
        "failed" to emptyList<Map<String, String>>(),
        "scanned" to 0,
        "skipped" to 0,
        "cancelled" to false,
        "truncated" to false,
    )

    private fun sizeError(message: String): Map<String, Any?> = mapOf<String, Any?>(
        "error" to message,
        "items" to emptyList<Map<String, Any>>(),
        "scanned" to 0,
        "skipped" to 0,
        "truncated" to false,
        "cancelled" to false,
    )
}
