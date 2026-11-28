package com.youssef.tuto14.android

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * Widget minimal : un seul bouton. Si le service d'accessibilité est actif,
 * il lance la file séquentielle des applications sélectionnées ; sinon il
 * ouvre l'application et demande à l'utilisateur d'activer le service.
 * Aucune télémétrie, aucun réseau.
 */
class HibernationWidgetProvider : AppWidgetProvider() {
    companion object {
        const val ACTION_HIBERNATE = "com.youssef.tuto14.android.HIBERNATE"
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.hibernation_widget)
            val intent = Intent(context, HibernationWidgetProvider::class.java).apply {
                action = ACTION_HIBERNATE
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            val pending = PendingIntent.getBroadcast(context, 0, intent, flags)
            views.setOnClickPendingIntent(R.id.hibernate_button, pending)
            appWidgetManager.updateAppWidget(id, views)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action != ACTION_HIBERNATE) return
        val prefs = context.getSharedPreferences(
            GoldenCleanAccessibilityService.PREFS,
            Context.MODE_PRIVATE,
        )
        val ignored = prefs.getStringSet(GoldenCleanAccessibilityService.KEY_IGNORED, emptySet())
            ?: emptySet()
        val selected = prefs.getStringSet(GoldenCleanAccessibilityService.KEY_SELECTED, emptySet())
            ?.filter { !ignored.contains(it) && !AppSafety.isCritical(context, it) }
            ?: emptyList()

        if (GoldenCleanAccessibilityService.isGranted(context) && selected.isNotEmpty()) {
            GoldenCleanAccessibilityService.forceStop(selected) { results ->
                GoldenCleanAccessibilityService.instance?.appendJournal(
                    mapOf("state" to "WIDGET", "results" to results.size),
                )
            }
            return
        }
        // Sans service actif : on ouvre l'application, jamais de simulation.
        prefs.edit().putBoolean(GoldenCleanAccessibilityService.KEY_OPEN_REQUEST, true).apply()
        val launch = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        try {
            context.startActivity(launch)
        } catch (_: Exception) {
        }
    }
}
