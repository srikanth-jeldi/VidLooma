package com.vidlooma.vidlooma

import java.util.UUID

// These are hints for the help screen only. Playback never depends on them.
internal fun networkHint(validated: Boolean, vpn: Boolean, proxy: Boolean): String = when {
    !validated -> "offline"
    vpn -> "vpn"
    proxy -> "proxy"
    else -> "online"
}

private val hiddenCharacters = Regex("""[\p{Cc}\u202A-\u202E\u2066-\u2069]""")
internal fun displayLabel(raw: String, maximum: Int): String {
    val text = raw.replace(hiddenCharacters, "").trim()
    return if (text.length <= maximum) text else text.take(maximum)
        .dropLastWhile { it.isHighSurrogate() }.trimEnd()
}

internal fun trustedVisit(expected: String, current: String?, origin: String, mainFrame: Boolean) =
    mainFrame && origin == "https://vidlooma.onrender.com" &&
        expected == current && isTrustedWatchUrl(expected)

// Lives only in the main process. A late callback from a closed :watch window
// must never put an old viewer's visits into the next viewer's library.
internal class VisitQueue {
    private val entries = linkedMapOf<String, Map<String, String>>()
    @Volatile var generation: String? = UUID.randomUUID().toString()
        private set

    @Synchronized fun remember(enabled: Boolean) {
        if (enabled == (generation != null)) return
        generation = if (enabled) UUID.randomUUID().toString() else null
        entries.clear()
    }

    @Synchronized fun add(stamp: String?, url: String, title: String, creator: String) {
        if (stamp == null || stamp != generation || !isTrustedWatchUrl(url)) return
        val name = displayLabel(title, 180)
        if (name.isEmpty()) return
        entries.remove(url)
        entries[url] = mapOf("url" to url, "title" to name, "creator" to displayLabel(creator, 96))
        if (entries.size > 32) entries.remove(entries.keys.first())
    }

    @Synchronized fun take(): List<Map<String, String>> = entries.values.toList().also { entries.clear() }

    @Synchronized fun clear() {
        if (generation != null) generation = UUID.randomUUID().toString()
        entries.clear()
    }
}
