package dev.ensui.halite.vault

import java.net.URLEncoder

/**
 * A setup key typed by hand ("Enter a setup key"), as the setup link a QR code would hold, so
 * it's added through the same checked path as a scanned or pasted link. Spaces and dashes are
 * ignored and letters may be any case (services print keys in groups); the key is Base32.
 */
object SetupKey {
    private val BASE32 = Regex("^[A-Z2-7]+=*$")

    /** The code settings under "More options" (vault.md §3): pre-set to what almost every service uses. */
    data class Options(val digits: Int = 6, val period: Int = 30, val algorithm: Algorithm = Algorithm.SHA1) {
        /** The collapsed row's summary: "6 digits, every 30 s, SHA-1". */
        val summary: String get() = "$digits digits, every $period s, ${algorithm.label}"

        /** The link's parameters for what differs from the defaults ("" when nothing does). */
        internal val parameters: String get() = buildString {
            if (digits != 6) append("&digits=$digits")
            if (period != 30) append("&period=$period")
            if (algorithm != Algorithm.SHA1) append("&algorithm=${algorithm.parameter}")
        }

        companion object {
            val DIGITS = listOf(6, 8)
            val PERIODS = listOf(30, 60)
        }
    }

    /** The algorithms the core makes codes with, as the screen names them and as the link does. */
    enum class Algorithm(val label: String, val parameter: String) {
        SHA1("SHA-1", "SHA1"),
        SHA256("SHA-256", "SHA256"),
        SHA512("SHA-512", "SHA512"),
    }

    /** The key without spaces, dashes or padding, upper case; null if it can't be a setup key. */
    fun normalise(key: String): String? {
        val k = key.filterNot { it.isWhitespace() || it == '-' }.uppercase().trimEnd('=')
        return k.takeIf { it.isNotEmpty() && BASE32.matches(it) }
    }

    /** The setup link for [service] and [account] with [key] and [options], or null if the key isn't one. */
    fun link(service: String, account: String, key: String, options: Options = Options()): String? {
        val secret = normalise(key) ?: return null
        val s = service.trim()
        val a = account.trim()
        val label = if (s.isEmpty()) enc(a) else "${enc(s)}:${enc(a)}"
        val issuer = if (s.isEmpty()) "" else "&issuer=${enc(s)}"
        return "otpauth://totp/$label?secret=$secret$issuer${options.parameters}"
    }

    // The String overload: the Charset one needs API 33 (minSdk is 30).
    private fun enc(text: String) = URLEncoder.encode(text, "UTF-8").replace("+", "%20")
}
