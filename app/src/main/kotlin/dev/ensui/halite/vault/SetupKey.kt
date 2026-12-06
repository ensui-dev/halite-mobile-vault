package dev.ensui.halite.vault

import java.net.URLEncoder

/**
 * A setup key typed by hand ("Enter a setup key"), as the setup link a QR code would hold, so
 * it's added through the same checked path as a scanned or pasted link. Spaces and dashes are
 * ignored and letters may be any case (services print keys in groups); the key is Base32.
 */
object SetupKey {
    private val BASE32 = Regex("^[A-Z2-7]+=*$")

    /** The key without spaces, dashes or padding, upper case; null if it can't be a setup key. */
    fun normalise(key: String): String? {
        val k = key.filterNot { it.isWhitespace() || it == '-' }.uppercase().trimEnd('=')
        return k.takeIf { it.isNotEmpty() && BASE32.matches(it) }
    }

    /** The setup link for [service] and [account] with [key], or null if the key isn't one. */
    fun link(service: String, account: String, key: String): String? {
        val secret = normalise(key) ?: return null
        val s = service.trim()
        val a = account.trim()
        val label = if (s.isEmpty()) enc(a) else "${enc(s)}:${enc(a)}"
        val issuer = if (s.isEmpty()) "" else "&issuer=${enc(s)}"
        return "otpauth://totp/$label?secret=$secret$issuer"
    }

    // The String overload: the Charset one needs API 33 (minSdk is 30).
    private fun enc(text: String) = URLEncoder.encode(text, "UTF-8").replace("+", "%20")
}
