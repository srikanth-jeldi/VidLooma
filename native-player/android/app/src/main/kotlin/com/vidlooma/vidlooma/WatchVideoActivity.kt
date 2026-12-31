package com.vidlooma.vidlooma

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.database.ContentObserver
import android.graphics.Bitmap
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewStartUpConfig
import java.util.Collections
import java.util.WeakHashMap
import java.util.concurrent.Executors

class WatchVideoActivity : Activity() {
    private lateinit var frame: FrameLayout
    private lateinit var loading: ProgressBar
    private lateinit var error: LinearLayout
    private lateinit var watchUrl: String
    private var webView: WebView? = null
    private var banner: WatchBanner? = null
    private var fullscreen: View? = null
    private var fullscreenCallback: WebChromeClient.CustomViewCallback? = null
    private var backCallback: OnBackInvokedCallback? = null
    private var opening = false
    // External links never supply account or preview state. The watch page
    // still verifies its own viewer session before showing any advertising.
    private val allowAds by lazy {
        intent.action == Intent.ACTION_VIEW || intent.getBooleanExtra(ALLOW_ADS, false)
    }
    private val previewAds by lazy {
        allowAds && intent.action != Intent.ACTION_VIEW && intent.getBooleanExtra(PREVIEW_ADS, false) &&
            (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val url = when {
            intent.action == Intent.ACTION_VIEW -> intent.dataString
                ?.substringBefore('?')
                ?.substringBefore('#')
                ?.let { link ->
                    if (link.startsWith(APP_WATCH_ORIGIN)) {
                        link.replaceFirst(APP_WATCH_ORIGIN, WEB_WATCH_ORIGIN)
                    } else link
                }
            intent.component?.className == "$packageName.SharedVideoLink" -> null
            else -> intent.getStringExtra(WATCH_URL)
        }
        if (url == null || !isWatchUrl(url)) {
            finish()
            return
        }
        watchUrl = url
        frame = FrameLayout(this).apply { setBackgroundColor(BACKGROUND) }
        loading = ProgressBar(this).apply { contentDescription = getString(R.string.watch_loading) }
        error = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            visibility = View.GONE
            addView(TextView(context).apply {
                setText(R.string.watch_network_error)
                setTextColor(Color.WHITE)
                gravity = Gravity.CENTER
            })
            addView(Button(context).apply {
                setText(R.string.watch_retry)
                setOnClickListener { startWatch() }
            })
        }
        frame.addView(loading, centered())
        frame.addView(error, centered())
        if (allowAds && !previewAds) {
            banner = createWatchBanner(this)
        }
        setContentView(banner?.layout(frame) ?: frame)
        if (Build.VERSION.SDK_INT >= 33) {
            backCallback = OnBackInvokedCallback { goBack() }.also {
                onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, it)
            }
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || !::frame.isInitialized || opening || webView != null) return
        opening = true
        // Allow Android to deliver window focus before initializing the WebView provider.
        frame.postDelayed({
            opening = false
            if (hasWindowFocus() && !isFinishing && !isDestroyed) startWatch()
        }, 250L)
    }

    @androidx.annotation.OptIn(WebViewCompat.ExperimentalAsyncStartUp::class)
    private fun startWatch() {
        if (opening) return
        opening = true
        error.visibility = View.GONE
        loading.visibility = View.VISIBLE
        try {
            if (Build.VERSION.SDK_INT >= 28 && !webViewConfigured) {
                WebView.setDataDirectorySuffix("vidlooma_watch")
                webViewConfigured = true
            }
            val config = WebViewStartUpConfig.Builder(webViewStartupExecutor).build()
            val callback = WebViewCompat.WebViewStartUpCallback {
                opening = false
                if (!isFinishing && !isDestroyed) loadWatch()
            }
            WebViewCompat.startUpWebView(applicationContext, config, callback)
        } catch (_: RuntimeException) {
            opening = false
            showError()
        }
    }

    private fun centered() = FrameLayout.LayoutParams(
        FrameLayout.LayoutParams.WRAP_CONTENT,
        FrameLayout.LayoutParams.WRAP_CONTENT,
        Gravity.CENTER,
    )

    private fun matchFrame() = FrameLayout.LayoutParams(
        FrameLayout.LayoutParams.MATCH_PARENT,
        FrameLayout.LayoutParams.MATCH_PARENT,
    )

    @SuppressLint("SetJavaScriptEnabled") // The first-party player uses script and a restricted watch URL.
    private fun loadWatch() {
        disposeWatch()
        error.visibility = View.GONE
        loading.visibility = View.VISIBLE
        val player = try {
            WebView(this)
        } catch (_: RuntimeException) {
            showError()
            return
        }
        webView = player
        player.setBackgroundColor(BACKGROUND)
        player.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            userAgentString += watchUserAgentSuffix(allowAds, previewAds)
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(player, false)
        banner?.attach(player, watchUrl)
        player.webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) {
                if (webView !== view) return
                banner?.resetPage()
                closeFullscreen()
                // The initial tap has expired by the end of a sponsor break.
                // Allow inline media and resume only on validated watch pages.
                view.settings.mediaPlaybackRequiresUserGesture = !isWatchUrl(url)
            }

            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                if (!request.isForMainFrame) return false
                val url = request.url.toString()
                val browserPage = when {
                    url == SUPPORT_URL -> "support"
                    url == ACCOUNT_DELETION_STUDIO_URL && view.url == ACCOUNT_DELETION_URL -> "account deletion"
                    url == PLAY_MANAGE_URL && view.url == ACCOUNT_DELETION_URL -> "Google Play subscriptions"
                    else -> null
                }
                if (browserPage != null && request.hasGesture()) {
                    try {
                        val browser = Intent(Intent.ACTION_VIEW, request.url)
                            .addCategory(Intent.CATEGORY_BROWSABLE)
                        startActivity(browser)
                    } catch (_: ActivityNotFoundException) {
                        Toast.makeText(
                            this@WatchVideoActivity,
                            "No browser could open $browserPage.",
                            Toast.LENGTH_LONG,
                        ).show()
                    }
                    return true
                }
                if (previewAds && url == PREMIUM_PREVIEW_URL) return false
                if (url == PREMIUM_URL || url == "$PREMIUM_URL#delete") {
                    if (!request.hasGesture()) return true
                    // Back from the native profile reopens this same shared
                    // video with fresh access rights after any account change.
                    startActivity(Intent(this@WatchVideoActivity, MainActivity::class.java)
                        .setAction(PremiumBridge.OPEN_PREMIUM)
                        .putExtra(WATCH_URL, watchUrl)
                        .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))
                    finish()
                    return true
                }
                return url !in WATCH_INFORMATION_URLS && !isWatchUrl(url)
            }

            override fun onPageFinished(view: WebView, url: String) {
                if (webView != view || error.visibility == View.VISIBLE) return
                loading.visibility = View.GONE
                if (url == watchUrl && view.url == watchUrl) banner?.observePage(view)
            }

            override fun onReceivedError(view: WebView, request: WebResourceRequest, failure: WebResourceError) {
                if (request.isForMainFrame && webView == view) showError()
            }

            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                if (webView == view) {
                    disposeWatch()
                    showError()
                }
                return true
            }
        }
        player.webChromeClient = object : WebChromeClient() {
            override fun onShowCustomView(view: View, callback: CustomViewCallback) {
                if (fullscreen != null || webView !== player || isFinishing || isDestroyed ||
                    error.visibility == View.VISIBLE || !isWatchUrl(player.url.orEmpty())) {
                    callback.onCustomViewHidden()
                    return
                }
                fullscreen = view
                fullscreenCallback = callback
                frame.addView(view, matchFrame())
                setFullscreen(true)
            }

            override fun onHideCustomView() {
                if (webView === player) closeFullscreen()
            }
        }
        frame.addView(player, 0, matchFrame())
        loadWithViewerSession(player)
    }

    private fun loadWithViewerSession(player: WebView) {
        val app = applicationContext
        val cookies = CookieManager.getInstance()
        SessionObserver.attach(this)
        // Clear first, then wait for each async cookie operation before the
        // initial request. Neither intents nor web-visible scripts carry tokens.
        cookies.setCookie(WEB_WATCH_ORIGIN, viewerCookie(null)) { cleared ->
            if (webView != player || isFinishing || isDestroyed) return@setCookie
            if (!cleared && cookies.getCookie(WEB_WATCH_ORIGIN).orEmpty()
                    .split(';').any { it.trimStart().startsWith("__Host-vidlooma_viewer=") }) {
                showError()
                return@setCookie
            }
            ViewerSessionProvider.worker.execute {
                val session = runCatching { ViewerSessionProvider.readFromWatch(app) }
                runOnUiThread {
                    if (webView != player || isFinishing || isDestroyed) return@runOnUiThread
                    val token = session.getOrNull()
                    when {
                        session.isFailure -> showError()
                        token == null -> player.loadUrl(watchUrl)
                        !viewerTokenPattern.matches(token) -> showError()
                        else -> cookies.setCookie(WEB_WATCH_ORIGIN, viewerCookie(token)) { saved ->
                            if (webView == player && !isFinishing && !isDestroyed) {
                                if (saved) player.loadUrl(watchUrl) else showError()
                            }
                        }
                    }
                }
            }
        }
    }

    private fun showError() {
        banner?.resetPage()
        closeFullscreen()
        loading.visibility = View.GONE
        webView?.visibility = View.GONE
        error.visibility = View.VISIBLE
        error.announceForAccessibility(getString(R.string.watch_network_error))
    }

    private fun disposeWatch() {
        banner?.resetPage()
        SessionObserver.screens.remove(this)
        closeFullscreen()
        webView?.let { player ->
            webView = null
            frame.removeView(player)
            player.destroy()
        }
    }

    private fun closeFullscreen() {
        val view = fullscreen ?: return
        val callback = fullscreenCallback
        fullscreen = null
        fullscreenCallback = null
        frame.removeView(view)
        setFullscreen(false)
        callback?.onCustomViewHidden()
    }

    @Suppress("DEPRECATION")
    private fun setFullscreen(enabled: Boolean) {
        banner?.setFullscreen(enabled)
        if (Build.VERSION.SDK_INT >= 30) {
            window.insetsController?.apply {
                systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                if (enabled) hide(WindowInsets.Type.systemBars()) else show(WindowInsets.Type.systemBars())
            }
        } else {
            window.decorView.systemUiVisibility = if (enabled) {
                View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
            } else 0
        }
    }

    private fun goBack() {
        if (fullscreen != null) {
            closeFullscreen()
            return
        }
        val player = webView
        val url = player?.url
        if (player != null && url != null && url in WATCH_INFORMATION_URLS && player.canGoBack()) {
            player.goBack()
        } else {
            finish()
        }
    }

    @Deprecated("Handles the Back button on devices before Android 13")
    override fun onBackPressed() = goBack()

    override fun onPause() {
        banner?.setForeground(false)
        webView?.onPause()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        webView?.onResume()
        banner?.setForeground(true)
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= 33) {
            backCallback?.let(onBackInvokedDispatcher::unregisterOnBackInvokedCallback)
        }
        banner?.destroy()
        banner = null
        disposeWatch()
        super.onDestroy()
    }

    // The dedicated :watch process can outlive its activities. Clear its cookie
    // even when logout occurs while no video is on screen.
    private object SessionObserver : ContentObserver(Handler(Looper.getMainLooper())) {
        val screens = Collections.newSetFromMap(WeakHashMap<WatchVideoActivity, Boolean>())
        private var observing = false

        fun attach(screen: WatchVideoActivity) {
            if (!observing) {
                val app = screen.applicationContext
                app.contentResolver.registerContentObserver(ViewerSessionProvider.uri(app), false, this)
                observing = true
            }
            screens.add(screen)
        }

        override fun onChange(selfChange: Boolean) {
            CookieManager.getInstance().setCookie(WEB_WATCH_ORIGIN, viewerCookie(null), null)
            for (screen in screens.toList()) {
                screen.disposeWatch()
                screen.finish()
            }
        }
    }

    companion object {
        private const val APP_WATCH_ORIGIN = "vidlooma://watch"
        private const val WEB_WATCH_ORIGIN = "https://vidlooma.onrender.com"
        const val PRIVACY_POLICY_URL = "$WEB_WATCH_ORIGIN/privacy"
        const val SUPPORT_URL = "$WEB_WATCH_ORIGIN/support"
        private const val ACCOUNT_DELETION_URL = "$WEB_WATCH_ORIGIN/account-deletion"
        private const val ACCOUNT_DELETION_STUDIO_URL = "$WEB_WATCH_ORIGIN/studio?account=delete"
        private const val PREMIUM_URL = "$WEB_WATCH_ORIGIN/premium"
        private val WATCH_INFORMATION_URLS = setOf(
            PRIVACY_POLICY_URL,
            ACCOUNT_DELETION_URL,
            "$WEB_WATCH_ORIGIN/community-guidelines",
        )
        private var webViewConfigured = false
        private val webViewStartupExecutor by lazy { Executors.newSingleThreadExecutor() }
        const val WATCH_URL = "com.vidlooma.vidlooma.WATCH_URL"
        const val ALLOW_ADS = "com.vidlooma.vidlooma.ALLOW_ADS"
        const val PREVIEW_ADS = "com.vidlooma.vidlooma.PREVIEW_ADS"
        private const val PREMIUM_PREVIEW_URL = "$WEB_WATCH_ORIGIN/premium?preview=1"
        private val BACKGROUND = Color.rgb(11, 16, 32)
        fun isWatchUrl(url: String) = isTrustedWatchUrl(url)
    }
}
