package com.youssef.tuto14.android

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.security.MessageDigest
import java.util.ArrayDeque
import java.util.Locale

/**
 * Comparateur de dossiers SAF : DEUX sélections ACTION_OPEN_DOCUMENT_TREE.
 *
 * L'énumération est strictement en lecture seule et bornée (2000 fichiers par
 * côté, profondeur 6). Les hashs ne sont calculés que pour les fichiers de
 * même taille. Aucune suppression n'est possible sans appel explicite avec
 * confirmation dans l'interface ; la corbeille SAF est utilisée si le
 * fournisseur la prend en charge, sinon leresultat le dit honnêtement.
 *
 * Nouveau canal dédié : aucun canal existant n'est modifié.
 */
class FolderComparePlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {

    companion object {
        const val CHANNEL = "com.youssef.tuto14/folder-compare"
        private const val REQUEST_LEFT = 3301
        private const val REQUEST_RIGHT = 3302
        private const val MAX_FILES = 2000
        private const val MAX_DEPTH = 6
        private const val MAX_HASH_BYTES = 64L * 1024 * 1024
        private const val MAX_HASHES = 300
    }

    private data class Doc(
        val id: String,
        val depth: Int,
        val name: String,
        val mime: String,
        val size: Long,
        val modified: Long,
    )

    private class SideState {
        var tree: Uri? = null
        var queue: ArrayDeque<Doc> = ArrayDeque()
        var items: MutableList<Map<String, Any>> = mutableListOf()
        var scanned = 0
        var skipped = 0
        var done = false
        var truncated = false

        fun reset() {
            tree = null
            resetProgress()
        }

        /** Relit un dossier déjà choisi sans perdre l'accès SAF. */
        fun resetProgress() {
            queue = ArrayDeque()
            items = mutableListOf()
            scanned = 0
            skipped = 0
            done = false
            truncated = false
        }
    }

    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingSide: String? = null
    private var pendingPickResult: MethodChannel.Result? = null
    private val sides = mapOf("left" to SideState(), "right" to SideState())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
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
        pendingSide = null
        pendingPickResult?.error("CANCELLED", "Sélection interrompue.", null)
        pendingPickResult = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickCompareTree" -> pick(call.argument<String>("side"), result)
            "scanCompareChunk" -> result.success(
                scanChunk(
                    call.argument<String>("side"),
                    call.argument<Int>("limit") ?: 60,
                )
            )
            "clearCompare" -> {
                clear(call.argument<String>("side"))
                result.success(true)
            }
            "resetCompareScan" -> {
                val key = if (call.argument<String>("side") == "right") "right" else "left"
                sides[key]?.resetProgress()
                result.success(true)
            }
            "compareResults" -> result.success(compare())
            "deleteCompareDocuments" -> result.success(
                delete(call.argument<List<String>>("uris") ?: emptyList())
            )
            else -> result.notImplemented()
        }
    }

    private fun clear(side: String?) {
        if (side == null) {
            sides.values.forEach { it.reset() }
        } else {
            sides[side]?.reset()
        }
    }

    private fun pick(side: String?, result: MethodChannel.Result) {
        val key = if (side == "right") "right" else "left"
        if (pendingSide != null) {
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
        pendingSide = key
        pendingPickResult = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(
                intent,
                if (key == "right") REQUEST_RIGHT else REQUEST_LEFT,
            )
        } catch (e: Exception) {
            pendingSide = null
            pendingPickResult = null
            result.error("PICK_FAILED", e.message ?: "Sélecteur SAF indisponible.", null)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val side = when (requestCode) {
            REQUEST_LEFT -> "left"
            REQUEST_RIGHT -> "right"
            else -> return false
        }
        if (pendingSide != side) return true
        val pending = sides[side] ?: return true
        val waiting = pendingPickResult
        pendingPickResult = null
        pendingSide = null
        pending.reset()
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            waiting?.success(null)
            return true
        }
        val uri = data.data!!
        val mask = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        val persisted = try {
            context.contentResolver.takePersistableUriPermission(uri, data.flags and mask)
            true
        } catch (_: Exception) {
            false
        }
        pending.tree = uri
        waiting?.success(
            mapOf<String, Any?>(
                "uri" to uri.toString(),
                "name" to (displayName(uri) ?: uri.lastPathSegment.orEmpty()),
                "persisted" to persisted,
            )
        )
        return true
    }

    private fun displayName(uri: Uri): String? {
        val projection = arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
        return try {
            context.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                    if (index >= 0) cursor.getString(index) else null
                } else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun scanChunk(side: String?, limit: Int): Map<String, Any?> {
        val key = if (side == "right") "right" else "left"
        val state = sides[key] ?: return errorResult("Côté inconnu.")
        val tree = state.tree ?: return errorResult(
            "Aucun dossier choisi pour le côté ${if (key == "left") "gauche" else "droit"}."
        )
        // Première tronce d'une lecture (ou relecture après reset) : on
        // remet la racine dans la file, sans toucher à l'accès SAF reçu.
        if (state.queue.isEmpty() && state.items.isEmpty() && !state.done) {
            try {
                state.queue.add(
                    Doc(
                        DocumentsContract.getTreeDocumentId(tree),
                        0,
                        "",
                        DocumentsContract.Document.MIME_TYPE_DIR,
                        0L,
                        0L,
                    )
                )
            } catch (e: Exception) {
                return errorResult("Dossier SAF illisible : ${e.message}")
            }
        }
        val chunkSize = limit.coerceIn(10, 100)
        val page = mutableListOf<Map<String, Any>>()
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        try {
            var operations = 0
            while (state.queue.isNotEmpty() &&
                page.size < chunkSize &&
                state.items.size < MAX_FILES &&
                operations < 1200
            ) {
                val doc = state.queue.removeFirst()
                operations++
                if (doc.mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                    if (doc.depth >= MAX_DEPTH) continue
                    val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, doc.id)
                    val cursor = context.contentResolver.query(children, projection, null, null, null)
                        ?: run { state.skipped++; continue }
                    cursor.use { c ->
                        while (c.moveToNext()) {
                            val id = c.getString(c.getColumnIndexOrThrow(projection[0])) ?: continue
                            val name = c.getString(c.getColumnIndexOrThrow(projection[1])) ?: id
                            val mime = c.getString(c.getColumnIndexOrThrow(projection[2]))
                                ?: "application/octet-stream"
                            val sizeIndex = c.getColumnIndex(projection[3])
                            val size = if (sizeIndex >= 0 && !c.isNull(sizeIndex)) c.getLong(sizeIndex) else 0L
                            val dateIndex = c.getColumnIndex(projection[4])
                            val modified = if (dateIndex >= 0 && !c.isNull(dateIndex)) c.getLong(dateIndex) else 0L
                            state.queue.add(Doc(id, doc.depth + 1, name, mime, size, modified))
                        }
                    }
                    continue
                }
                state.scanned++
                val documentUri = DocumentsContract.buildDocumentUriUsingTree(tree, doc.id).toString()
                page.add(
                    mapOf(
                        "uri" to documentUri,
                        "name" to doc.name,
                        "size" to doc.size,
                        "modified" to doc.modified,
                        "mime" to doc.mime,
                    )
                )
            }
        } catch (e: SecurityException) {
            state.done = true
            return errorResult("Accès SAF refusé : ${e.message}")
        } catch (e: Exception) {
            state.done = true
            return errorResult("Lecture SAF impossible : ${e.message}")
        }
        state.items.addAll(page)
        state.done = state.queue.isEmpty() || state.items.size >= MAX_FILES
        state.truncated = state.items.size >= MAX_FILES && state.queue.isNotEmpty()
        return mapOf(
            "error" to null,
            "items" to page,
            "scanned" to state.scanned,
            "skipped" to state.skipped,
            "done" to state.done,
            "truncated" to state.truncated,
        )
    }

    private fun errorResult(message: String): Map<String, Any?> = mapOf(
        "error" to message,
        "items" to emptyList<Map<String, Any>>(),
        "scanned" to 0,
        "skipped" to 0,
        "done" to true,
        "truncated" to false,
    )

    private fun sha256(uri: Uri): String? {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        try {
            context.contentResolver.openInputStream(uri)?.use { input ->
                while (true) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    if (read > 0) digest.update(buffer, 0, read)
                }
            } ?: return null
        } catch (_: Exception) {
            return null
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    /** Comparaison strictement locale, sans écriture. */
    private fun compare(): Map<String, Any?> {
        val left = sides["left"]!!
        val right = sides["right"]!!
        if (left.tree == null || right.tree == null) {
            return mapOf("error" to "Choisis les deux dossiers avant de comparer.")
        }
        val leftByName = left.items.groupBy { it["name"].toString().lowercase(Locale.ROOT) }
        val rightByName = right.items.groupBy { it["name"].toString().lowercase(Locale.ROOT) }
        val onlyLeft = mutableListOf<Map<String, Any?>>()
        val onlyRight = mutableListOf<Map<String, Any?>>()
        val different = mutableListOf<Map<String, Any?>>()
        val identical = mutableListOf<Map<String, Any?>>()
        var hashesComputed = 0
        for ((name, items) in leftByName) {
            val match = rightByName[name]
            if (match == null) {
                items.forEach { onlyLeft.add(it + mapOf("reason" to "Présent seulement à gauche")) }
                continue
            }
            // Appariement conservateur : même nom et même taille, un pour un.
            val used = mutableSetOf<Int>()
            for (item in items) {
                val size = (item["size"] as? Long) ?: 0L
                val candidate = match.indices.firstOrNull { index ->
                    index !in used && ((match[index]["size"] as? Long) ?: 0L) == size
                }
                if (candidate == null) {
                    different.add(item + mapOf("reason" to "Taille différente ou nombre différent"))
                    continue
                }
                used.add(candidate)
                val other = match[candidate]
                var same = true
                var hash: String? = null
                if (size in 1..MAX_HASH_BYTES && hashesComputed < MAX_HASHES) {
                    hashesComputed++
                    val a = sha256(Uri.parse(item["uri"].toString()))
                    val b = sha256(Uri.parse(other["uri"].toString()))
                    hash = a
                    same = a != null && b != null && a == b
                } else {
                    same = false
                }
                val pair = item + mapOf(
                    "rightUri" to other["uri"].toString(),
                    "rightSize" to other["size"].toString().toLongOrNull(),
                    "hash" to (hash ?: ""),
                    "hashChecked" to (hash != null),
                )
                if (same) identical.add(pair + mapOf("reason" to "Nom, taille et SHA-256 identiques"))
                else different.add(
                    pair + mapOf(
                        "reason" to if (hash == null) "Hash non vérifié (limite ou lecture impossible)"
                        else "Contenu différent (SHA-256)",
                    )
                )
            }
            for (index in match.indices) {
                if (index !in used) {
                    onlyRight.add(match[index] + mapOf("reason" to "Nombre ou taille différent à droite"))
                }
            }
        }
        for ((name, items) in rightByName) {
            if (!leftByName.containsKey(name)) {
                items.forEach { onlyRight.add(it + mapOf("reason" to "Présent seulement à droite")) }
            }
        }
        return mapOf(
            "error" to null,
            "onlyLeft" to onlyLeft,
            "onlyRight" to onlyRight,
            "different" to different,
            "identical" to identical,
            "leftScanned" to left.items.size,
            "rightScanned" to right.items.size,
            "leftTruncated" to left.truncated,
            "rightTruncated" to right.truncated,
            "hashesComputed" to hashesComputed,
        )
    }

    /** Suppression explicite via SAF uniquement, jamais hors des deux arbres choisis. */
    private fun delete(uris: List<String>): Map<String, Any?> {
        val trees = sides.values.mapNotNull { it.tree?.toString() }
        if (trees.isEmpty()) {
            return mapOf(
                "count" to 0, "freedBytes" to 0L, "skipped" to uris.size,
                "trashed" to 0, "deleted" to 0,
                "failed" to listOf(mapOf("uri" to "", "reason" to "Aucun dossier comparé.")),
                "error" to "Aucune suppression effectuée.",
            )
        }
        var count = 0
        var freed = 0L
        var trashed = 0
        var deleted = 0
        var skipped = 0
        val failed = mutableListOf<Map<String, String>>()
        for (raw in uris) {
            val uri = try { Uri.parse(raw) } catch (_: Exception) {
                skipped++
                failed.add(mapOf("uri" to raw, "reason" to "URI invalide."))
                continue
            }
            if (!DocumentsContract.isDocumentUri(context, uri) ||
                trees.none { tree -> uri.toString().startsWith(tree + "/") }
            ) {
                skipped++
                failed.add(mapOf("uri" to raw, "reason" to "Hors des dossiers choisis."))
                continue
            }
            val size = try {
                context.contentResolver.query(
                    uri,
                    arrayOf(DocumentsContract.Document.COLUMN_SIZE),
                    null, null, null,
                )?.use { c ->
                    if (c.moveToFirst()) {
                        val i = c.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
                        if (i >= 0 && !c.isNull(i)) c.getLong(i) else 0L
                    } else 0L
                } ?: 0L
            } catch (_: Exception) { 0L }
            var done = false
            var method = "delete"
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.R) {
                done = try {
                    context.contentResolver.call(uri, "android:trashDocument", null, null) != null
                } catch (_: Exception) { false }
                if (done) method = "trash"
            }
            if (!done) {
                done = try {
                    DocumentsContract.deleteDocument(context.contentResolver, uri)
                    true
                } catch (_: Exception) { false }
            }
            if (done) {
                count++
                freed += size
                if (method == "trash") trashed++ else deleted++
            } else {
                skipped++
                failed.add(
                    mapOf("uri" to raw, "reason" to "Corbeille et suppression refusées par Android.")
                )
            }
        }
        return mapOf(
            "count" to count,
            "freedBytes" to freed,
            "skipped" to skipped,
            "trashed" to trashed,
            "deleted" to deleted,
            "failed" to failed,
            "error" to null,
        )
    }
}
