package com.vidlooma.vidlooma

import android.view.View
import android.webkit.WebView

// A one-way suppression hint, never an entitlement. No account or purchase
// information is exposed, even when the viewer state is still loading.
internal fun watchUserAgentSuffix(allowAds: Boolean, previewAds: Boolean) =
    " VidLoomaAndroid/1" + when {
        !allowAds -> " VidLoomaAdsOff/1"
        previewAds -> " VidLoomaAdPreview/1"
        else -> ""
    }

// The no-ads source set returns null. The watch page remains usable even on a
// device with no consent provider, no ad fill or an outdated WebView.
internal interface WatchBanner {
    fun layout(player: View): View
    fun attach(player: WebView, url: String)
    fun observePage(player: WebView)
    fun resetPage()
    fun setForeground(active: Boolean)
    fun setFullscreen(active: Boolean)
    fun destroy()
}

internal fun allowWatchBannerSignal(
    expected: String,
    current: String?,
    origin: String,
    mainFrame: Boolean,
    signal: String?,
) = mainFrame && origin == "https://vidlooma.onrender.com" && expected == current &&
    isTrustedWatchUrl(expected) && signal == "free"
