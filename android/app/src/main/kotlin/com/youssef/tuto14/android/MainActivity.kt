package com.youssef.tuto14.android

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(DeviceStatsPlugin())
        // Sélecteur JSON pour l'import des réglages, sur un canal distinct.
        flutterEngine.plugins.add(SettingsPickerPlugin())
        // Synchronisation locale LAN, sur son propre canal dédié.
        flutterEngine.plugins.add(LanSyncPlugin())
        // Lecture des autorisations et ouverture des réglages système.
        flutterEngine.plugins.add(PermissionPlugin())
        // Hibernation best-effort des applications en arrière-plan.
        flutterEngine.plugins.add(HibernationPlugin())
        // Comparateur SAF à deux arbre, sur un canal dédié (nouveau).
        flutterEngine.plugins.add(FolderComparePlugin())
        // Arborescence SAF lazy et quarantaine par déplacement (canal dédié).
        flutterEngine.plugins.add(TreeBrowserPlugin())
        // Commande vocale ponctuelle (RecognizerIntent), sans permission micro.
        flutterEngine.plugins.add(VoiceCommandPlugin())
        requestNotificationPermission()
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 2001)
        }
    }
}
