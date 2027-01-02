package com.vidlooma.vidlooma

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.provider.Settings

// Shared by the Flutter host and the dedicated Android watch process.
internal fun browser(url: String) = Intent(Intent.ACTION_VIEW, Uri.parse(url))
    .addCategory(Intent.CATEGORY_BROWSABLE)

internal fun networkSettings() = arrayOf(Intent(Settings.ACTION_WIRELESS_SETTINGS), Intent(Settings.ACTION_SETTINGS))

internal fun Activity.tryOpen(vararg choices: Intent): Boolean {
    for (intent in choices) {
        try {
            startActivity(intent)
            return true
        } catch (_: ActivityNotFoundException) {
            // Some devices lack Google Play or vendor-specific settings.
        } catch (_: SecurityException) {
            // A device policy may restrict the destination.
        }
    }
    return false
}

internal fun networkStatus(context: Context): String = try {
    val manager = checkNotNull(context.getSystemService(ConnectivityManager::class.java))
    val active = manager.activeNetwork
    val capabilities = active?.let { manager.getNetworkCapabilities(it) }
    when {
        active == null -> "offline"
        capabilities == null -> "unknown"
        else -> networkHint(
            validated = capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED),
            vpn = capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN),
            proxy = manager.defaultProxy != null,
        )
    }
} catch (_: RuntimeException) {
    "unknown"
}
