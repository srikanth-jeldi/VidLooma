package com.vidlooma.vidlooma

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class HubPolicyTest {
    private val origin = "https://vidlooma.onrender.com"
    private val watch = "$origin/s/c15be663-9b82-42b3-bb6e-614ca584cbe9"
    private val second = watch.replace("/s/", "/v/")

    @Test fun networkHintsGiveOfflinePriorityAndDistinguishVpnAndProxy() {
        assertEquals("offline", networkHint(false, true, true))
        assertEquals("vpn", networkHint(true, true, true))
        assertEquals("proxy", networkHint(true, false, true))
        assertEquals("online", networkHint(true, false, false))
    }

    @Test fun onlyCanonicalMainFrameOnCurrentPageIsTrusted() {
        assertTrue(trustedVisit(watch, watch, origin, true))
        assertTrue(trustedVisit(second, second, origin, true))
        assertFalse(trustedVisit(watch, watch, origin, false))
        assertFalse(trustedVisit(watch, watch, "$origin.example.org", true))
        assertFalse(trustedVisit(watch, second, origin, true))
        assertFalse(trustedVisit(watch, null, origin, true))
        for (raw in listOf("$origin/privacy", "$watch#password", "$watch?access=abc")) {
            assertFalse(trustedVisit(raw, raw, origin, true))
        }
    }

    @Test fun onlyPublicFieldsSurviveAndVisitsAreDeduplicatedInTimeOrder() {
        val queue = VisitQueue()
        val stamp = queue.generation
        queue.add(stamp, watch, "First", "Creator")
        queue.add(stamp, second, "Second", "")
        queue.add(stamp, watch, " Updated\n", "Creator\u202E")
        queue.add(stamp, "$watch?key=abc", "Secret", "Creator")
        queue.add(stamp, second, " ", "Creator")
        assertEquals(listOf(
            mapOf("url" to second, "title" to "Second", "creator" to ""),
            mapOf("url" to watch, "title" to "Updated", "creator" to "Creator"),
        ), queue.take())
        assertTrue(queue.take().isEmpty())
        assertEquals("a", displayLabel("a🎞b", 2))
    }

    @Test fun accountChangeOrOptOutDropsInFlightCallbacksAndOldHistory() {
        val queue = VisitQueue()
        val original = queue.generation
        queue.add(original, watch, "First", "")
        queue.clear()
        queue.add(original, watch, "Late", "")
        assertTrue(queue.take().isEmpty())
        val next = queue.generation
        queue.add(next, watch, "Second", "")
        queue.remember(false)
        queue.clear()
        assertNull(queue.generation)
        queue.add(next, watch, "Late", "")
        queue.add(null, watch, "Disabled", "")
        assertTrue(queue.take().isEmpty())
        queue.remember(true)
        queue.add(next, watch, "Late", "")
        queue.add(queue.generation, watch, "Third", "")
        assertEquals("Third", queue.take().single()["title"])
    }

    @Test fun boundedWhenMainWindowIsNotRunning() {
        val queue = VisitQueue()
        for (index in 0..50) {
            queue.add(queue.generation, watch.dropLast(2) + index.toString().padStart(2, '0'), "$index", "")
        }
        val result = queue.take()
        assertEquals(32, result.size)
        assertEquals("19", result.first()["title"])
        assertEquals("50", result.last()["title"])
    }
}
