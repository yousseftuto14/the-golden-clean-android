package com.youssef.tuto14.android

import android.app.DownloadManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.widget.Toast

/// Action "Télécharger" de la notification de mise à jour.
/// Le fichier est déposé dans Téléchargements/The Golden Clean et apparaît
/// immédiatement dans le gestionnaire de fichiers Android.
class UpdateActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_DOWNLOAD) return
        val url = intent.getStringExtra("url")
        if (url.isNullOrBlank()) return
        val name = intent.getStringExtra("name")?.ifBlank { "update.apk" } ?: "update.apk"

        try {
            val request = DownloadManager.Request(Uri.parse(url))
                .setTitle("The Golden Clean")
                .setDescription("Mise à jour $name")
                .setNotificationVisibility(
                    DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED,
                )
                .setDestinationInExternalPublicDir(
                    Environment.DIRECTORY_DOWNLOADS,
                    "The Golden Clean/$name",
                )
                .setAllowedOverMetered(true)
                .setAllowedOverRoaming(true)
            val manager =
                context.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            manager.enqueue(request)
            Toast.makeText(context, "Téléchargement lancé dans Téléchargements", Toast.LENGTH_SHORT).show()
        } catch (_: Exception) {
            Toast.makeText(context, "Téléchargement impossible", Toast.LENGTH_SHORT).show()
        }
    }

    companion object {
        const val ACTION_DOWNLOAD = "com.youssef.tuto14.android.DOWNLOAD_UPDATE"
    }
}
