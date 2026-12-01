package dev.ensui.halite.authenticator

import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricManager.Authenticators.DEVICE_CREDENTIAL
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import javax.crypto.Cipher
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine

/** The person dismissed the prompt. */
class CancelledException : Exception("Cancelled.")

/** Shows the system prompt and authenticates a Keystore cipher with it. */
fun interface Prompter {
    /** The authenticated cipher; [CancelledException] if dismissed. */
    suspend fun authenticate(cipher: Cipher, title: String, subtitle: String?): Cipher
}

/** androidx.biometric's prompt: fingerprint, face or the screen-lock PIN (D29). */
class BiometricPrompter(private val activity: () -> FragmentActivity) : Prompter {
    override suspend fun authenticate(cipher: Cipher, title: String, subtitle: String?): Cipher =
        suspendCancellableCoroutine { cont ->
            val host = activity()
            val prompt = BiometricPrompt(
                host,
                ContextCompat.getMainExecutor(host),
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                        val c = result.cryptoObject?.cipher
                        if (c != null) cont.resume(c) else cont.resumeWithException(IllegalStateException("No cipher."))
                    }

                    override fun onAuthenticationError(code: Int, message: CharSequence) {
                        val cancelled = code == BiometricPrompt.ERROR_USER_CANCELED ||
                            code == BiometricPrompt.ERROR_CANCELED || code == BiometricPrompt.ERROR_NEGATIVE_BUTTON
                        cont.resumeWithException(if (cancelled) CancelledException() else Exception(message.toString()))
                    }
                },
            )
            val info = BiometricPrompt.PromptInfo.Builder()
                .setTitle(title)
                .apply { if (!subtitle.isNullOrEmpty()) setSubtitle(subtitle) }
                .setAllowedAuthenticators(BIOMETRIC_STRONG or DEVICE_CREDENTIAL)
                .build()
            prompt.authenticate(info, BiometricPrompt.CryptoObject(cipher))
            cont.invokeOnCancellation { prompt.cancelAuthentication() }
        }
}
