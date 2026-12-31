package com.vidlooma.vidlooma

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClient.BillingResponseCode
import com.android.billingclient.api.BillingClient.ProductType
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Only returns Play's purchase evidence. The server alone verifies and acknowledges it. */
internal class PremiumBridge(
    private val host: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    private val handler = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "com.vidlooma.vidlooma/premium")
    private var openPremium = false
    private var returnWatch: String? = null
    private var disposed = false
    private var billing: BillingClient? = null
    private var connected = false
    private val waiting = mutableMapOf<Request, (BillingClient) -> Unit>()
    private val requests = mutableSetOf<Request>()
    private var buying: Request? = null
    private var launched = false
    private var shownPrices = emptyMap<String, Price>()

    init {
        channel.setMethodCallHandler(this)
        host.intent?.let { handleIntent(it, notify = false) }
    }

    fun handleIntent(intent: Intent, notify: Boolean = true) {
        if (intent.action != OPEN_PREMIUM || disposed) return
        openPremium = true
        // MainActivity is exported. Only ever accept a validated first-party
        // watch URL, never an arbitrary callback intent or return destination.
        returnWatch = intent.getStringExtra(WatchVideoActivity.WATCH_URL)
            ?.takeIf(::isTrustedWatchUrl)
        intent.removeExtra(WatchVideoActivity.WATCH_URL)
        intent.action = Intent.ACTION_MAIN
        if (notify) channel.invokeMethod("openPremium", null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "consumeOpenPremium" -> {
                val pending = openPremium
                openPremium = false
                result.success(pending)
            }
            "readSession", "saveSession", "clearSession" -> session(call, result)
            "returnFromPremium" -> {
                val url = returnWatch
                returnWatch = null
                if (url != null && !host.isFinishing && !host.isDestroyed) {
                    host.startActivity(Intent(host, WatchVideoActivity::class.java)
                        .putExtra(WatchVideoActivity.WATCH_URL, url)
                        .putExtra(WatchVideoActivity.ALLOW_ADS, call.argument<Boolean>("allowAds") == true))
                }
                result.success(null)
            }
            "manage" -> openUrl(PLAY_MANAGE_URL, result)
            "refundHelp" -> openUrl("https://support.google.com/googleplay/answer/15574897", result)
            "plans" -> connect(Request(result)) { request, client -> queryPlans(request, client) }
            "restore" -> connect(Request(result), ::restore)
            "purchase" -> {
                val viewer = call.argument<String>("viewerId").orEmpty()
                val plan = call.argument<String>("basePlanId").orEmpty()
                if (!viewerIdPattern.matches(viewer) || plan !in shownPrices) {
                    result.error("plan", "Sign in and reload your Premium plans.", null)
                } else if (buying != null) {
                    result.error("busy", "A Google Play purchase is already in progress.", null)
                } else {
                    val purchase = Request(result)
                    buying = purchase
                    connect(purchase) { request, client -> queryPlans(request, client, viewer, plan) }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun session(call: MethodCall, result: MethodChannel.Result) {
        val app = host.applicationContext
        val token = if (call.method == "saveSession") call.argument<String>("token") else null
        if (call.method == "saveSession" && !viewerTokenPattern.matches(token.orEmpty())) {
            result.error("session", "Invalid session. Please sign in again.", null)
            return
        }
        ViewerSessionProvider.worker.execute {
            val outcome = runCatching {
                when (call.method) {
                    "readSession" -> ViewerSessionProvider.read(app)
                    else -> {
                        ViewerSessionProvider.save(app, token)
                        null
                    }
                }
            }
            handler.post {
                if (!disposed) {
                    if (outcome.isSuccess) result.success(outcome.getOrNull())
                    else result.error("session", "Secure account storage is unavailable. Please retry.", null)
                }
            }
        }
    }

    private fun openUrl(url: String, result: MethodChannel.Result) {
        try {
            host.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addCategory(Intent.CATEGORY_BROWSABLE))
            result.success(null)
        } catch (_: RuntimeException) {
            result.error("browser", "Could not open Google Play. Please check your browser.", null)
        }
    }

    // A setup, query or checkout callback can arrive late, including after the
    // Flutter engine is destroyed. Each request resolves at most once.
    private inner class Request(private val result: MethodChannel.Result) {
        private val timeout = Runnable {
            fail("Google Play took too long. Use Restore purchases if you paid.")
        }
        init {
            requests.add(this)
            handler.postDelayed(timeout, 25_000L)
        }
        fun beginCheckout() {
            handler.removeCallbacks(timeout)
            handler.postDelayed(timeout, 10 * 60_000L)
        }
        fun run(block: () -> Unit) {
            if (this !in requests) return
            try {
                block()
            } catch (_: RuntimeException) {
                fail()
            }
        }
        private fun complete(): Boolean {
            if (!requests.remove(this)) return false
            handler.removeCallbacks(timeout)
            waiting.remove(this)
            if (this == buying) {
                buying = null
                launched = false
            }
            return true
        }
        fun success(value: Any) {
            if (complete()) result.success(value)
        }
        fun fail(message: String = "Google Play is unavailable. Please try again.") {
            if (complete()) result.error("billing", message, null)
        }
    }

    private fun connect(request: Request, action: (Request, BillingClient) -> Unit) {
        request.run {
            val existing = billing
            if (existing != null && connected) {
                action(request, existing)
                return@run
            }
            waiting[request] = { client -> action(request, client) }
            if (existing != null) return@run
            val client = BillingClient.newBuilder(host)
                .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
                .enableAutoServiceReconnection()
                .setListener { result, purchases ->
                    handler.post { if (!disposed) purchasesUpdated(result.responseCode, purchases.orEmpty()) }
                }
                .build()
            billing = client
            handler.postDelayed({ if (client == billing && !connected) setup(client, false) }, 15_000L)
            try {
                client.startConnection(object : BillingClientStateListener {
                    override fun onBillingSetupFinished(result: BillingResult) {
                        handler.post { setup(client, result.responseCode == BillingResponseCode.OK) }
                    }
                    // BillingClient reconnects automatically for subsequent API calls.
                    override fun onBillingServiceDisconnected() = Unit
                })
            } catch (_: RuntimeException) {
                setup(client, false)
            }
        }
    }

    private fun setup(client: BillingClient, ready: Boolean) {
        if (client != billing || connected || disposed) return
        connected = ready
        if (!ready) {
            billing = null
            client.endConnection()
        }
        val actions = waiting.toMap()
        waiting.clear()
        for ((request, action) in actions) {
            if (ready) request.run { action(client) } else request.fail()
        }
    }

    private data class Price(val label: String, val micros: Long, val currency: String)
    private data class Plan(val price: Price, val offerToken: String)

    private fun availablePlans(product: ProductDetails): Map<String, Plan> = buildMap {
        for (offer in product.subscriptionOfferDetails.orEmpty()) {
            val phase = offer.pricingPhases.pricingPhaseList.singleOrNull() ?: continue
            if (offer.transitionPlanDetails != null || !isStandardPlan(
                    offer.basePlanId, offer.offerId, phase.billingPeriod,
                    phase.recurrenceMode == ProductDetails.RecurrenceMode.INFINITE_RECURRING,
                    offer.installmentPlanDetails != null, phase.priceAmountMicros,
                )) continue
            val price = Price(phase.formattedPrice, phase.priceAmountMicros, phase.priceCurrencyCode)
            put(offer.basePlanId, Plan(price, offer.offerToken))
        }
    }

    // Refresh details when buying. Do not cache Play offer tokens or launch a
    // purchase if the user's previously displayed price has changed.
    private fun queryPlans(request: Request, client: BillingClient, viewer: String? = null, planId: String? = null) {
        val product = QueryProductDetailsParams.Product.newBuilder()
            .setProductType(ProductType.SUBS).setProductId(PREMIUM_PRODUCT).build()
        val params = QueryProductDetailsParams.newBuilder().setProductList(listOf(product)).build()
        client.queryProductDetailsAsync(params) { response, details ->
            handler.post {
                request.run {
                    if (response.responseCode != BillingResponseCode.OK) return@run request.fail()
                    val subscription = details.productDetailsList.singleOrNull {
                        it.productId == PREMIUM_PRODUCT && it.productType == ProductType.SUBS
                    } ?: return@run request.fail("Premium plans are unavailable for this Google Play account.")
                    val plans = availablePlans(subscription)
                    if (viewer == null || planId == null) {
                        shownPrices = plans.mapValues { it.value.price }
                        request.success(premiumPeriods.keys.mapNotNull { id ->
                            plans[id]?.let { mapOf("basePlanId" to id, "price" to it.price.label) }
                        })
                    } else {
                        val selected = plans[planId]
                        if (selected == null || shownPrices[planId] != selected.price) {
                            request.fail("Your selected plan changed. Reload prices before continuing.")
                        } else {
                            launch(request, client, viewer, subscription, selected)
                        }
                    }
                }
            }
        }
    }

    private fun launch(request: Request, client: BillingClient, viewer: String, product: ProductDetails, plan: Plan) {
        if (!host.hasWindowFocus() || host.isFinishing || host.isDestroyed) {
            return request.fail("Return to VidLooma and try again.")
        }
        val selection = BillingFlowParams.ProductDetailsParams.newBuilder()
            .setProductDetails(product).setOfferToken(plan.offerToken).build()
        val params = BillingFlowParams.newBuilder()
            .setObfuscatedAccountId(viewer)
            .setProductDetailsParamsList(listOf(selection)).build()
        launched = true
        request.beginCheckout()
        val response = client.launchBillingFlow(host, params)
        if (response.responseCode != BillingResponseCode.OK) purchasesUpdated(response.responseCode, emptyList())
    }

    private fun receipt(purchase: Purchase) = playReceipt(
        host.packageName, purchase.packageName, purchase.productsList.map { it.productId },
        purchase.purchaseState, purchase.purchaseToken,
    )

    private fun purchasesUpdated(code: Int, purchases: List<Purchase>) {
        val request = buying
        val receipts = purchases.mapNotNull(::receipt)
        if (request == null || !launched) {
            if (code == BillingResponseCode.OK && receipts.isNotEmpty()) channel.invokeMethod("purchasesUpdated", null)
            return
        }
        when (code) {
            BillingResponseCode.USER_CANCELED -> request.success(mapOf("state" to "cancelled"))
            BillingResponseCode.ITEM_ALREADY_OWNED -> request.success(mapOf("state" to "owned"))
            BillingResponseCode.OK -> {
                // Restore checks all receipts if Play delivered multiple purchases at once.
                if (receipts.isEmpty()) request.fail("No Premium order found. Try Restore purchases.")
                else request.success(receipts.singleOrNull() ?: mapOf("state" to "owned"))
            }
            else -> request.fail("Checkout could not finish. Use Restore purchases if you paid.")
        }
    }

    private fun restore(request: Request, client: BillingClient) {
        val params = QueryPurchasesParams.newBuilder().setProductType(ProductType.SUBS).build()
        client.queryPurchasesAsync(params) { response, purchases ->
            handler.post {
                request.run {
                    if (response.responseCode == BillingResponseCode.OK) {
                        request.success(purchases.mapNotNull(::receipt))
                    } else request.fail("Could not restore purchases. Check Google Play and retry.")
                }
            }
        }
    }

    fun dispose() {
        disposed = true
        requests.toList().forEach { it.fail("Google Play closed. Restore purchases when you return.") }
        handler.removeCallbacksAndMessages(null)
        channel.setMethodCallHandler(null)
        billing?.endConnection()
        billing = null
    }

    companion object {
        const val OPEN_PREMIUM = "com.vidlooma.vidlooma.OPEN_PREMIUM"
    }
}
