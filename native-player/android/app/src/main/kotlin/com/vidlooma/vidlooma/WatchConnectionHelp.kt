package com.vidlooma.vidlooma

import android.app.Activity
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import kotlin.math.roundToInt

// App links can open :watch without ever launching the Flutter activity.
internal class WatchConnectionHelp(
    private val host: Activity,
    private val retry: () -> Unit,
) : ScrollView(host) {
    private val accent = 0xFF8BEBFF.toInt()
    private lateinit var message: TextView
    private fun dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()

    init {
        visibility = View.GONE
        isFillViewport = true
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = minOf(MeasureSpec.getSize(widthMeasureSpec), dp(512))
        super.onMeasure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), heightMeasureSpec)
    }

    fun refresh() {
        if (!::message.isInitialized) buildCard()
        ViewerSessionProvider.worker.execute {
            val status = networkStatus(host.applicationContext)
            post {
                if (host.isDestroyed || visibility != View.VISIBLE) return@post
                message.setText(when (status) {
                    "offline" -> R.string.watch_network_offline
                    "online" -> R.string.watch_network_online
                    "vpn" -> R.string.watch_network_vpn
                    "proxy" -> R.string.watch_network_proxy
                    else -> R.string.watch_network_generic
                })
            }
        }
    }

    private fun buildCard() {
        val outer = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(16), dp(54), dp(16), dp(54))
        }
        val card = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(20), dp(24), dp(20), dp(12))
            background = GradientDrawable(
                GradientDrawable.Orientation.TL_BR,
                intArrayOf(0xFF271F41.toInt(), 0xFF151628.toInt(), 0xFF131B2D.toInt()),
            ).apply {
                cornerRadius = dp(28).toFloat()
                setStroke(dp(1), 0xFF3B3558.toInt())
            }
        }
        card.addView(ImageView(context).apply {
            setImageResource(R.mipmap.ic_launcher)
            background = GradientDrawable().apply { cornerRadius = dp(16).toFloat() }
            clipToOutline = true
        }, dp(64), dp(64))
        card.addView(TextView(context).apply {
            setText(R.string.watch_network_error)
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            setPadding(0, dp(20), 0, dp(10))
            textSize = 23f
            setTypeface(typeface, Typeface.BOLD)
        })
        message = TextView(context).apply {
            setText(R.string.watch_network_generic)
            setTextColor(0xFFC8C6DA.toInt())
            gravity = Gravity.CENTER
            textSize = 16f
            setLineSpacing(0f, 1.2f)
            setPadding(0, 0, 0, dp(14))
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        card.addView(message)
        card.action(R.string.watch_settings, fill = true) { open(*networkSettings()) }
        card.action(R.string.watch_retry, outline = true, click = retry)
        card.action(R.string.watch_support) { open(browser(WatchVideoActivity.SUPPORT_URL)) }
        outer.addView(card, MATCH_PARENT, WRAP_CONTENT)
        addView(outer, MATCH_PARENT, WRAP_CONTENT)
    }

    private fun LinearLayout.action(label: Int, fill: Boolean = false, outline: Boolean = false, click: () -> Unit) {
        addView(Button(context).apply {
            setText(label)
            isAllCaps = false
            minHeight = dp(52)
            textSize = 16f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(if (fill) 0xFF101D31.toInt() else accent)
            setOnClickListener { click() }
            background = RippleDrawable(
                ColorStateList.valueOf(0x337277E0), GradientDrawable().apply {
                    setColor(if (fill) accent else Color.TRANSPARENT)
                    cornerRadius = dp(26).toFloat()
                    if (outline) setStroke(dp(1), 0xFF685F8B.toInt())
                }, null,
            )
            setPadding(dp(12), dp(10), dp(12), dp(10))
        }, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { topMargin = dp(10) })
    }

    private fun open(vararg choices: Intent) {
        if (!host.tryOpen(*choices)) Toast.makeText(context, R.string.watch_unavailable, Toast.LENGTH_LONG).show()
    }
}
