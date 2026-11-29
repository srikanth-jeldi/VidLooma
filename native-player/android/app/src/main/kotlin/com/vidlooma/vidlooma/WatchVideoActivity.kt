package com.vidlooma.vidlooma

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewTreeObserver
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
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher

class WatchVideoActivity : Activity() {
    private lateinit var frame: FrameLayout
    private lateinit var loading: ProgressBar
    private lateinit var error: LinearLayout
    private lateinit var watchUrl: String
    private var webView: WebView? = null
    private var fullscreen: View? = null
    private var fullscreenCallback: WebChromeClient.CustomViewCallback? = null
    private var backCallback: OnBackInvokedCallback? = null

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val url = when {
            intent.action == Intent.ACTION_VIEW -> intent.dataString
                ?.takeIf { it.startsWith(APP_WATCH_ORIGIN) }
                ?.replaceFirst(APP_WATCH_ORIGIN, WEB_WATCH_ORIGIN)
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
                setOnClickListener { loadWatch() }
            })
        }
        frame.addView(loading, centered())
        frame.addView(error, centered())
        setContentView(frame)
        if (Build.VERSION.SDK_INT >= 33) {
            backCallback = OnBackInvokedCallback { goBack() }.also {
                onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, it)
            }
        }
        frame.viewTreeObserver.addOnPreDrawListener(object : ViewTreeObserver.OnPreDrawListener {
            override fun onPreDraw(): Boolean {
                frame.viewTreeObserver.removeOnPreDrawListener(this)
                frame.post { if (!isFinishing && !isDestroyed) loadWatch() }
                return true
            }
        })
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
            if (Build.VERSION.SDK_INT >= 28 && !webViewConfigured) {
                WebView.setDataDirectorySuffix("vidlooma_watch")
                webViewConfigured = true
            }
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
            userAgentString += " VidLoomaAndroid/1"
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(player, false)
        player.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                request.isForMainFrame && !isWatchUrl(request.url.toString())

            override fun onPageFinished(view: WebView, url: String) {
                if (webView == view) loading.visibility = View.GONE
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
                if (fullscreen != null) {
                    callback.onCustomViewHidden()
                    return
                }
                fullscreen = view
                fullscreenCallback = callback
                frame.addView(view, matchFrame())
                setFullscreen(true)
            }

            override fun onHideCustomView() = closeFullscreen()
        }
        frame.addView(player, 0, matchFrame())
        player.loadUrl(watchUrl)
    }

    private fun showError() {
        loading.visibility = View.GONE
        webView?.visibility = View.GONE
        error.visibility = View.VISIBLE
        error.announceForAccessibility(getString(R.string.watch_network_error))
    }

    private fun disposeWatch() {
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
        if (fullscreen != null) closeFullscreen() else finish()
    }

    @Deprecated("Handles the Back button on devices before Android 13")
    override fun onBackPressed() = goBack()

    override fun onPause() {
        webView?.onPause()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        webView?.onResume()
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= 33) {
            backCallback?.let(onBackInvokedDispatcher::unregisterOnBackInvokedCallback)
        }
        disposeWatch()
        super.onDestroy()
    }

    companion object {
        private const val APP_WATCH_ORIGIN = "vidlooma://watch"
        private const val WEB_WATCH_ORIGIN = "https://vidlooma.onrender.com"
        private var webViewConfigured = false
        const val WATCH_URL = "com.vidlooma.vidlooma.WATCH_URL"
        private val BACKGROUND = Color.rgb(11, 16, 32)
        private val WATCH_LINK = Regex("""https://vidlooma\.onrender\.com/[sv]/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}""")

        fun isWatchUrl(url: String) = WATCH_LINK.matches(url)
    }
}
