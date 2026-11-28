package com.youssef.tuto14.android

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.provider.Settings
import android.view.inputmethod.InputMethodManager
import android.accessibilityservice.AccessibilityServiceInfo
import android.view.accessibility.AccessibilityManager
import java.util.Locale

/**
 * Garde unique partagée par l'analyseur, la machine à états, le service
 * d'accessibilité et le widget. Conservatrice par construction : en cas de
 * doute, l'application est protégée et aucune action n'est proposée.
 */
object AppSafety {
    private const val SETTINGS_PKG = "com.android.settings"
    private const val SYSTEMUI_PKG = "com.android.systemui"
    private const val PHONE_PKG = "com.android.phone"
    private const val GMS_PKG = "com.google.android.gms"

    private val criticalMarkers = listOf(
        "alarm", "clock", "deskclock", "messag", "sms", "mms", "phone",
        "telecom", "dialer", "contact", "email", "mail", "security",
        "defender", "antivirus", "deviceadmin", "android", "systemui",
    )

    /** Protection statique : système, messagerie, alarmes, sécurité, soi-même. */
    fun isProtected(context: Context, packageName: String): Boolean {
        if (packageName.isEmpty()) return true
        if (packageName == context.packageName) return true
        val lower = packageName.lowercase(Locale.getDefault())
        if (criticalMarkers.any { lower.contains(it) }) return true
        if (packageName in setOf(SETTINGS_PKG, SYSTEMUI_PKG, PHONE_PKG, GMS_PKG)) return true
        return try {
            val info = context.packageManager.getApplicationInfo(packageName, 0)
            (info.flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP)) != 0
        } catch (e: Exception) {
            true
        }
    }

    fun isCritical(context: Context, packageName: String): Boolean =
        isProtected(context, packageName)

    /** Protections dynamiques : lanceur actif, clavier actif, services d'accessibilité actifs. */
    fun dynamicallyProtected(context: Context): Set<String> {
        val result = mutableSetOf<String>()
        try {
            val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
            context.packageManager.resolveActivity(home, PackageManager.MATCH_DEFAULT_ONLY)
                ?.activityInfo?.packageName?.let { result.add(it) }
        } catch (_: Exception) {
        }
        try {
            val ime = context.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
            ime.enabledInputMethodList.forEach { result.add(it.packageName) }
        } catch (_: Exception) {
        }
        try {
            val am = context.getSystemService(Context.ACCESSIBILITY_SERVICE) as AccessibilityManager
            (am.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK) ?: emptyList())
                .forEach { result.add(it.resolveInfo.serviceInfo.packageName) }
        } catch (_: Exception) {
        }
        // Écran verrouillé / réglages : jamais touchés.
        result.add(SETTINGS_PKG)
        result.add(SYSTEMUI_PKG)
        result.add(context.packageName)
        return result
    }

    /** Vrai si l'application est déjà arrêtée : ne jamais la tenter. */
    fun isAlreadyStopped(context: Context, packageName: String): Boolean = try {
        val info = context.packageManager.getApplicationInfo(packageName, 0)
        (info.flags and ApplicationInfo.FLAG_STOPPED) != 0
    } catch (e: Exception) {
        true
    }

    /** Détection du mode ADB/Shizuku : uniquement si réellement disponible. */
    fun hasSecureSettings(context: Context): Boolean = try {
        Settings.Secure.getInt(context.contentResolver, "adb_enabled", 0) == 1
    } catch (e: Exception) {
        false
    }
}
