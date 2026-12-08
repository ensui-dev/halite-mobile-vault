package sh.halite.vault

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

/** The prompt failed (lockout, hardware, …): [code] is BiometricPrompt's, the text the system's. */
class PromptFailedException(code: Int, system: String) : Exception("BiometricPrompt error $code: $system")

/** Shows the system prompt and authenticates a Keystore cipher with it. */
fun interface Prompter {
    /**
     * The authenticated cipher; [CancelledException] if dismissed. With [screenLockOnly], only
     * the screen lock is offered, not a fingerprint or face (DM29, after they changed).
     */
    suspend fun authenticate(cipher: Cipher, title: String, subtitle: String?, screenLockOnly: Boolean): Cipher
}

/** androidx.biometric's prompt: fingerprint, face or the screen-lock PIN (D29). */
class BiometricPrompter(private val activity: () -> FragmentActivity) : Prompter {
    override suspend fun authenticate(cipher: Cipher, title: String, subtitle: String?, screenLockOnly: Boolean): Cipher =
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
                        // Cancels, and the system cancelling it (the app left the screen), stay silent.
                        val cancelled = code == BiometricPrompt.ERROR_USER_CANCELED ||
                            code == BiometricPrompt.ERROR_CANCELED || code == BiometricPrompt.ERROR_NEGATIVE_BUTTON
                        // The system's text is for the log only: Vault shows its own sentence.
                        cont.resumeWithException(if (cancelled) CancelledException() else PromptFailedException(code, message.toString()))
                    }
                },
            )
            val info = BiometricPrompt.PromptInfo.Builder()
                .setTitle(title)
                .apply { if (!subtitle.isNullOrEmpty()) setSubtitle(subtitle) }
                // The screen lock alone with a CryptoObject needs API 30, the app's minimum.
                .setAllowedAuthenticators(if (screenLockOnly) DEVICE_CREDENTIAL else BIOMETRIC_STRONG or DEVICE_CREDENTIAL)
                .build()
            prompt.authenticate(info, BiometricPrompt.CryptoObject(cipher))
            cont.invokeOnCancellation { prompt.cancelAuthentication() }
        }
}
