package com.vidlooma.vidlooma

import com.android.billingclient.api.Purchase

internal const val PREMIUM_PRODUCT = "vidlooma_premium"
internal const val PLAY_MANAGE_URL =
    "https://play.google.com/store/account/subscriptions?sku=$PREMIUM_PRODUCT&package=com.vidlooma.vidlooma"
internal val viewerTokenPattern = Regex("[a-f0-9]{64}")
internal val viewerIdPattern = Regex("[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}")
private val watchLink = Regex("""https://vidlooma\.onrender\.com/[sv]/${viewerIdPattern.pattern}""")
internal fun isTrustedWatchUrl(url: String) = watchLink.matches(url)
internal val premiumPeriods = mapOf(
    "monthly" to "P1M",
    "three-months" to "P3M",
    "six-months" to "P6M",
    "annual" to "P1Y",
)

// Match only a single, standard auto-renewing price. A mismatched duration,
// trial, installment or prepaid plan would make the checkout label misleading.
internal fun isStandardPlan(
    planId: String,
    offerId: String?,
    period: String,
    recurring: Boolean,
    installment: Boolean,
    priceMicros: Long,
): Boolean = offerId == null && premiumPeriods[planId] == period && recurring &&
    !installment && priceMicros > 0

internal fun viewerCookie(token: String?): String {
    require(token == null || viewerTokenPattern.matches(token))
    // Omit Domain and any persistent expiration. A guest explicitly deletes the
    // previous value, including when a fresh process starts from an App Link.
    val value = token ?: "; Max-Age=0"
    return "__Host-vidlooma_viewer=$value; Secure; HttpOnly; SameSite=Lax; Path=/"
}

/** Do not submit a pending token or an unrelated product to the verification endpoint. */
internal fun playReceipt(
    appPackage: String,
    purchasePackage: String,
    products: List<String>,
    state: Int,
    token: String,
): Map<String, String>? {
    if (purchasePackage != appPackage || PREMIUM_PRODUCT !in products) return null
    return when (state) {
        Purchase.PurchaseState.PENDING -> mapOf("state" to "pending")
        Purchase.PurchaseState.PURCHASED -> token.takeIf { it.isNotBlank() }
            ?.let { mapOf("state" to "purchased", "purchaseToken" to it) }
        else -> null
    }
}
