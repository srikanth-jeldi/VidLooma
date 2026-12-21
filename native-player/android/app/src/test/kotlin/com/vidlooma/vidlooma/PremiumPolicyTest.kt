package com.vidlooma.vidlooma

import com.android.billingclient.api.Purchase.PurchaseState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class PremiumPolicyTest {
    @Test fun onlyStandardBillingTermsAreAccepted() {
        for ((id, period) in mapOf("monthly" to "P1M", "three-months" to "P3M",
            "six-months" to "P6M", "annual" to "P1Y")) {
            assertTrue(isStandardPlan(id, null, period, true, false, 1_000_000))
            assertFalse(isStandardPlan(id, null, "P1W", true, false, 1_000_000))
            assertFalse(isStandardPlan(id, "free-trial", period, true, false, 1_000_000))
            assertFalse(isStandardPlan(id, null, period, false, false, 1_000_000))
            assertFalse(isStandardPlan(id, null, period, true, true, 1_000_000))
            assertFalse(isStandardPlan(id, null, period, true, false, 0))
        }
        assertFalse(isStandardPlan("other", null, "P1M", true, false, 1_000_000))
    }

    @Test fun cookieIsSessionOnlyAndClearedForGuests() {
        val token = "ab".repeat(32)
        assertEquals("__Host-vidlooma_viewer=$token; Secure; HttpOnly; SameSite=Lax; Path=/", viewerCookie(token))
        assertEquals("__Host-vidlooma_viewer=; Max-Age=0; Secure; HttpOnly; SameSite=Lax; Path=/", viewerCookie(null))
        for (bad in listOf("", "a".repeat(63), "a".repeat(65), "g".repeat(64), "$token; Domain=example.org")) {
            assertThrows(IllegalArgumentException::class.java) { viewerCookie(bad) }
        }
    }

    @Test fun billingAccountUsesOpaqueId() {
        assertTrue(viewerIdPattern.matches("c15be663-9b82-42b3-bb6e-614ca584cbe9"))
        assertFalse(viewerIdPattern.matches("viewer@example.org"))
        assertFalse(viewerIdPattern.matches("a".repeat(64)))
    }

    @Test fun watchReturnOnlyAcceptsExactFirstPartyRoutes() {
        val id = "c15be663-9b82-42b3-bb6e-614ca584cbe9"
        for (path in listOf("s", "v")) {
            val watch = "https://vidlooma.onrender.com/$path/$id"
            assertTrue(isTrustedWatchUrl(watch))
            assertFalse(isTrustedWatchUrl(watch.replace("https:", "http:")))
            assertFalse(isTrustedWatchUrl(watch.replace(".com/", ".com.example.org/")))
            assertFalse(isTrustedWatchUrl("$watch?redirect=bad"))
            assertFalse(isTrustedWatchUrl("$watch#fragment"))
            assertFalse(isTrustedWatchUrl("$watch/../../studio"))
        }
    }

    @Test fun pendingAndUnspecifiedPurchasesCannotSendTokens() {
        val product = listOf(PREMIUM_PRODUCT)
        assertEquals(mapOf("state" to "pending"),
            playReceipt("app", "app", product, PurchaseState.PENDING, "before-payment"))
        assertNull(playReceipt("app", "app", product, PurchaseState.UNSPECIFIED_STATE, "unknown"))
    }

    @Test fun onlyCompletedVidLoomaOrdersReturnPurchaseEvidence() {
        val product = listOf(PREMIUM_PRODUCT)
        val purchased = PurchaseState.PURCHASED
        assertNull(playReceipt("app", "other", product, purchased, "receipt"))
        assertNull(playReceipt("app", "app", listOf("other"), purchased, "receipt"))
        assertNull(playReceipt("app", "app", product, purchased, " "))
        assertEquals(mapOf("state" to "purchased", "purchaseToken" to "receipt"),
            playReceipt("app", "app", product, purchased, "receipt"))
    }
}
