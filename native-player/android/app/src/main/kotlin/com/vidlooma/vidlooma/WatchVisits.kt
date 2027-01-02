package com.vidlooma.vidlooma

import android.webkit.WebView
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import org.json.JSONObject

// Receive only the two display labels from a trusted, ready top-level page.
// Never read passwords, cookies, media sources, request headers or query data.
internal class WatchVisits {
    var generation: String? = null
    private var active: WebView? = null
    private var installed = false

    fun reset() {
        active = null
    }

    fun attach(player: WebView, url: String) {
        installed = false
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) return
        WebViewCompat.addWebMessageListener(
            player, "VidLoomaRecent", setOf("https://vidlooma.onrender.com"),
        ) { view, message, origin, main, _ ->
            val stamp = generation ?: return@addWebMessageListener
            if (view !== active || !trustedVisit(url, view.url, origin.toString().removeSuffix("/"), main)) {
                return@addWebMessageListener
            }
            val data = runCatching { message.data }.getOrNull() ?: return@addWebMessageListener
            if (data.length > 2048) return@addWebMessageListener
            val labels = runCatching { JSONObject(data) }.getOrNull() ?: return@addWebMessageListener
            val title = labels.opt("title") as? String ?: return@addWebMessageListener
            val creator = labels.opt("creator") as? String ?: return@addWebMessageListener
            if (title.isBlank()) return@addWebMessageListener
            active = null
            ViewerSessionProvider.recordVisit(view.context.applicationContext, stamp, url, title, creator)
        }
        installed = true
    }

    fun observePage(player: WebView) {
        if (!installed || generation == null) return
        active = player
        // watch-permalink is populated only after access and block checks.
        // It remains populated after the user taps Play and the address hides.
        player.evaluateJavascript("""
            (() => {
              const address = document.getElementById('watch-address');
              if (!address || window.vidloomaRecentObserver) return;
              const send = () => {
                if (document.getElementById('watch-permalink')?.value !== location.href) return;
                const title = document.getElementById('watch-title')?.textContent.trim();
                if (!title) return;
                const creator = document.querySelector('#watch-creator:not([hidden]) span')?.textContent || '';
                window.vidloomaRecentObserver.disconnect();
                window.VidLoomaRecent?.postMessage(JSON.stringify({
                    title: title.slice(0, 240), creator: creator.slice(0, 120)
                }));
              };
              window.vidloomaRecentObserver = new MutationObserver(send);
              window.vidloomaRecentObserver.observe(address, {attributes:true, attributeFilter:['hidden']});
              send();
            })();
        """.trimIndent(), null)
    }
}
