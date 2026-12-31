package com.vidlooma.vidlooma

import android.app.Activity
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.webkit.WebView
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import com.google.android.libraries.ads.mobile.sdk.MobileAds
import com.google.android.libraries.ads.mobile.sdk.banner.AdSize
import com.google.android.libraries.ads.mobile.sdk.banner.AdView
import com.google.android.libraries.ads.mobile.sdk.banner.BannerAd
import com.google.android.libraries.ads.mobile.sdk.banner.BannerAdRequest
import com.google.android.libraries.ads.mobile.sdk.common.AdLoadCallback
import com.google.android.libraries.ads.mobile.sdk.common.LoadAdError
import com.google.android.libraries.ads.mobile.sdk.initialization.InitializationConfig
import com.google.android.ump.ConsentInformation
import com.google.android.ump.ConsentRequestParameters
import com.google.android.ump.UserMessagingPlatform
import java.util.concurrent.Executors

internal fun createWatchBanner(host: Activity): WatchBanner? =
    WatchAds(host)

private class WatchAds(private val host: Activity) : WatchBanner {
    private val root = LinearLayout(host).apply { orientation = LinearLayout.VERTICAL }
    private val slot = LinearLayout(host).apply {
        visibility = View.GONE
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        setBackgroundColor(Color.rgb(15, 19, 37))
    }
    private val title = TextView(host).apply {
        text = host.getString(R.string.watch_advertisement)
        setTextColor(Color.LTGRAY)
        textSize = 12f
        setPadding(0, dp(12), 0, dp(6))
        visibility = View.GONE
    }
    private val options = Button(host).apply {
        setText(R.string.watch_ad_privacy)
        setTextColor(Color.CYAN)
        setBackgroundColor(Color.TRANSPARENT)
        isAllCaps = false
        visibility = View.GONE
        setOnClickListener { showPrivacyOptions() }
    }
    private val holder = FrameLayout(host)
    private val consent by lazy { UserMessagingPlatform.getConsentInformation(host) }
    private var foreground = false
    private var fullscreen = false
    private var destroyed = false
    private var keyboard = false
    private var observing: WebView? = null
    private var free = false
    private var asking = false
    private var consentChecked = false
    private var consentReady = false
    private var privacyRequired = false
    private var requestWidth = 0
    private var adView: AdView? = null
    private var loaded = false

    private fun dp(size: Int) = (size * host.resources.displayMetrics.density).toInt()

    override fun layout(player: View): View {
        // A sibling row reserves its own space. It never covers video controls.
        root.addView(player, LinearLayout.LayoutParams(MATCH_PARENT, 0, 1f))
        root.addView(slot, MATCH_PARENT, WRAP_CONTENT)
        slot.addView(title, WRAP_CONTENT, WRAP_CONTENT)
        slot.addView(holder, WRAP_CONTENT, WRAP_CONTENT)
        slot.addView(options, WRAP_CONTENT, WRAP_CONTENT)
        ViewCompat.setOnApplyWindowInsetsListener(root) { _, insets ->
            val edges = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            slot.setPadding(edges.left, 0, edges.right, edges.bottom)
            keyboard = insets.isVisible(WindowInsetsCompat.Type.ime())
            update()
            insets
        }
        root.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> update() }
        return root
    }

    override fun attach(player: WebView, url: String) {
        // Only probe WebView features after :watch has selected its data directory.
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) return
        WebViewCompat.addWebMessageListener(
            player, "VidLoomaWatchAds", setOf("https://vidlooma.onrender.com"),
        ) { view, message, origin, main, _ ->
            if (observing !== view || !main) return@addWebMessageListener
            val next = allowWatchBannerSignal(url, view.url, origin.toString().removeSuffix("/"), main,
                runCatching { message.data }.getOrNull())
            if (next == free) return@addWebMessageListener
            free = next
            if (!free) clearAd()
            update()
        }
    }

    override fun observePage(player: WebView) {
        if (destroyed) return
        observing = player
        // No JavaScript bridge exposes Android methods, identity or payment data.
        // Older servers that don't emit the free signal remain ad-free.
        player.evaluateJavascript("""
            (() => {
              const target = document.documentElement;
              const card = document.getElementById('watch-card');
              const player = document.getElementById('playback-video-container');
              const send = () => window.VidLoomaWatchAds?.postMessage(
                target.dataset.vidloomaWatchAds === 'free' && card && !card.hasAttribute('data-playing') &&
                player?.hidden ? 'free' : 'off');
              if (!window.vidloomaAdObserver) {
                window.vidloomaAdObserver = new MutationObserver(send);
                window.vidloomaAdObserver.observe(target, {attributes:true,attributeFilter:['data-vidlooma-watch-ads']});
                if (card) window.vidloomaAdObserver.observe(card, {attributes:true,attributeFilter:['data-playing']});
                if (player) window.vidloomaAdObserver.observe(player, {attributes:true,attributeFilter:['hidden']});
              }
              send();
            })();
        """.trimIndent(), null)
    }

    override fun setForeground(active: Boolean) { foreground = active; update() }
    override fun setFullscreen(active: Boolean) { fullscreen = active; update() }
    override fun resetPage() {
        observing = null
        free = false
        clearAd()
        requestWidth = 0
        update()
    }
    override fun destroy() {
        destroyed = true
        resetPage()
    }

    private fun eligible() = !destroyed && !host.isFinishing && !host.isDestroyed &&
        foreground && !fullscreen && !keyboard && free && root.height >= dp(480)

    private fun widthDp() = ((root.width - slot.paddingLeft - slot.paddingRight) /
        host.resources.displayMetrics.density).toInt().coerceAtMost(728)

    private fun update() {
        if (!eligible() || widthDp() < 320) {
            slot.visibility = View.GONE
            return
        }
        if (requestWidth != 0 && requestWidth != widthDp()) {
            clearAd()
            requestWidth = 0
        }
        title.visibility = if (loaded) View.VISIBLE else View.GONE
        holder.visibility = title.visibility
        options.visibility = if (privacyRequired) View.VISIBLE else View.GONE
        options.isEnabled = !asking
        slot.visibility = if (loaded || privacyRequired) View.VISIBLE else View.GONE
        if (asking) return
        if (!consentChecked) {
            asking = true
            consentChecked = true
            consent.requestConsentInfoUpdate(host, ConsentRequestParameters.Builder().build(), {
                if (eligible()) {
                    UserMessagingPlatform.loadAndShowConsentFormIfRequired(host) { error ->
                        finishConsent(error == null)
                    }
                } else finishConsent(false)
            }, { finishConsent(false) })
        } else if (consentReady && consent.canRequestAds() && requestWidth == 0) {
            requestWidth = widthDp()
            requestBanner(requestWidth)
        }
    }

    private fun finishConsent(success: Boolean) {
        if (destroyed) return
        asking = false
        consentReady = success && consent.canRequestAds()
        privacyRequired = consent.privacyOptionsRequirementStatus ==
            ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED
        update()
    }

    private fun showPrivacyOptions() {
        if (!eligible() || !privacyRequired || asking) return
        asking = true
        consentReady = false
        clearAd()
        requestWidth = 0
        update()
        UserMessagingPlatform.showPrivacyOptionsForm(host) { error ->
            if (!destroyed && error != null) {
                Toast.makeText(host, R.string.watch_ad_privacy_error, Toast.LENGTH_SHORT).show()
            }
            finishConsent(error == null)
        }
    }

    private fun requestBanner(width: Int) {
        val app = host.applicationContext
        // Initialization can preload ads. Do this only after consent, once per
        // :watch process and off the main thread. No mediation adapters are used.
        sdkExecutor.execute {
            val ready = runCatching {
                if (!initialized) {
                    MobileAds.initialize(app, InitializationConfig.Builder(BuildConfig.ADS_APP_ID).build()) {}
                    initialized = true
                }
            }.isSuccess
            handler.post {
                if (!ready || !eligible() || width != requestWidth ||
                    !consentReady || !consent.canRequestAds() || adView != null) return@post
                try {
                    val size = AdSize.getLargeAnchoredAdaptiveBannerAdSize(host, width)
                    val request = BannerAdRequest.Builder(BuildConfig.WATCH_BANNER_ID, size).build()
                    val view = AdView(host)
                    adView = view
                    holder.addView(view, WRAP_CONTENT, WRAP_CONTENT)
                    view.loadAd(request, object : AdLoadCallback<BannerAd> {
                        override fun onAdLoaded(ad: BannerAd) {
                            handler.post {
                                if (adView !== view) return@post
                                loaded = true
                                update()
                            }
                        }
                        override fun onAdFailedToLoad(adError: LoadAdError) {
                            handler.post {
                                if (adView !== view) return@post
                                clearAd()
                                update()
                            }
                        }
                    })
                } catch (_: RuntimeException) {
                    clearAd()
                    update()
                }
            }
        }
    }

    private fun clearAd() {
        val old = adView
        adView = null
        loaded = false
        holder.removeAllViews()
        old?.destroy()
    }

    companion object {
        private val handler = Handler(Looper.getMainLooper())
        private val sdkExecutor = Executors.newSingleThreadExecutor()
        private var initialized = false
    }
}
