package sh.halite.vault

/** What the scanner saw in one camera frame. */
sealed interface Scan {
    /** A setup code, added as this account. */
    data class Added(val id: Long) : Scan

    /** A QR code that isn't a two-factor setup code. */
    data object NotASetupCode : Scan

    /** No QR code. */
    data object Nothing : Scan
}

/**
 * When the scanner says "That QR code isn't a two-factor setup code." (vault.md §4): after
 * [SHOW_AFTER_MS] on a QR code that isn't one. The count restarts if that code is out of the frame
 * for more than [GAP_MS]; once shown, the sentence goes when no such code has been seen for
 * [HIDE_AFTER_MS] (or a setup code is found, which ends the scan).
 */
class ScanNotice {
    private var since: Long? = null
    private var lastSeen: Long? = null
    private var shown = false

    /** One frame's result at [now] (ms); returns whether the sentence shows. */
    fun frame(scan: Scan, now: Long): Boolean {
        val last = lastSeen
        if (scan == Scan.NotASetupCode) {
            if (since == null || last == null || now - last > GAP_MS) since = now
            lastSeen = now
            if (now - (since ?: now) >= SHOW_AFTER_MS) shown = true
        } else {
            if (scan is Scan.Added) shown = false
            if (last == null || now - last > GAP_MS) since = null
            if (shown && (last == null || now - last >= HIDE_AFTER_MS)) shown = false
        }
        return shown
    }

    companion object {
        const val SHOW_AFTER_MS = 5_000L
        const val GAP_MS = 1_000L
        const val HIDE_AFTER_MS = 2_000L
        const val SENTENCE = "That QR code isn't a two-factor setup code."
    }
}
