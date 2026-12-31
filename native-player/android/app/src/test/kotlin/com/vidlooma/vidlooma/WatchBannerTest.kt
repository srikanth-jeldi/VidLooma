package com.vidlooma.vidlooma

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WatchBannerTest {
    private val origin = "https://vidlooma.onrender.com"
    private val watch = "$origin/s/c15be663-9b82-42b3-bb6e-614ca584cbe9"

    @Test fun suppressionAppliesToBothNormalAndPreviewPlayback() {
        val host = " VidLoomaAndroid/1"
        assertEquals(host, watchUserAgentSuffix(allowAds = true, previewAds = false))
        assertEquals("$host VidLoomaAdPreview/1", watchUserAgentSuffix(allowAds = true, previewAds = true))
        for (preview in listOf(false, true)) {
            assertEquals("$host VidLoomaAdsOff/1", watchUserAgentSuffix(allowAds = false, previewAds = preview))
        }
    }

    @Test fun onlyExplicitFreeResponseCanDisplayAdvertising() {
        assertTrue(allowWatchBannerSignal(watch, watch, origin, true, "free"))
        for (signal in listOf("premium", "error", "unknown", "paid", "sponsor", "pending", "", null)) {
            assertFalse(allowWatchBannerSignal(watch, watch, origin, true, signal))
        }
    }

    @Test fun stalePageOtherOriginFramesAndLinksRemainAdFree() {
        assertFalse(allowWatchBannerSignal(watch, watch, origin, false, "free"))
        assertFalse(allowWatchBannerSignal(watch, watch, "$origin.example.org", true, "free"))
        assertFalse(allowWatchBannerSignal(watch, watch.replace("/s/", "/v/"), origin, true, "free"))
        assertFalse(allowWatchBannerSignal(watch, null, origin, true, "free"))
        for (path in listOf("$origin/privacy", "$origin/premium", "$watch?preview-ads=1")) {
            assertFalse(allowWatchBannerSignal(path, path, origin, true, "free"))
        }
    }
}
