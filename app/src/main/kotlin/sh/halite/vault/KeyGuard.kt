package sh.halite.vault

import android.app.KeyguardManager
import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricManager.Authenticators.DEVICE_CREDENTIAL
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Whether the device can protect the vault key with the user's authentication. */
enum class Availability { READY, NO_SCREEN_LOCK, UNAVAILABLE }

/** The hardware key was invalidated (new biometrics): restore from the backup. */
class KeyInvalidatedException : Exception("New fingerprints or faces were added to this phone, so Halite Vault's key no longer works.")

/** The phone has no screen lock, so no key can be kept behind it. */
class NoScreenLockException : Exception("Set a screen lock to use Halite Vault")

/** There is no vault key in the Keystore. */
class NoKeyException : Exception("Halite Vault's key is missing.")

/**
 * The hardware key that wraps the vault's data key. Every use needs the user's fingerprint,
 * face or screen-lock PIN (decisions D29, D30): the cipher it hands out only works after the
 * biometric prompt authenticates it.
 */
interface KeyGuard {
    fun availability(): Availability
    fun keyExists(): Boolean
    fun createKey()
    fun deleteKey()

    /** A cipher to wrap a new data key (authenticate it with the prompt first). */
    fun wrapCipher(): Cipher

    /** A cipher to unwrap a wrapped key (`iv` = its first 12 bytes). */
    fun unwrapCipher(wrapped: ByteArray): Cipher
}

/** Wrapped key layout: the 12-byte GCM nonce, then ciphertext and tag. */
object Wrapped {
    const val IV_LEN = 12

    fun join(cipher: Cipher, ciphertext: ByteArray): ByteArray = cipher.iv + ciphertext

    /** Unwraps into [out] (allocated by the caller, so it can wipe it) and returns its length. */
    fun open(cipher: Cipher, wrapped: ByteArray, out: ByteArray): Int =
        cipher.doFinal(wrapped, IV_LEN, wrapped.size - IV_LEN, out, 0)
}

/** The Android Keystore implementation: AES-256-GCM, StrongBox when the device has it. */
class AndroidKeyGuard(private val context: Context) : KeyGuard {
    private val alias = "halite-vault-key"

    private fun keyStore(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    override fun availability(): Availability {
        val keyguard = context.getSystemService(KeyguardManager::class.java)
        if (!keyguard.isDeviceSecure) return Availability.NO_SCREEN_LOCK
        return when (BiometricManager.from(context).canAuthenticate(BIOMETRIC_STRONG or DEVICE_CREDENTIAL)) {
            BiometricManager.BIOMETRIC_SUCCESS -> Availability.READY
            BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> Availability.NO_SCREEN_LOCK
            else -> Availability.UNAVAILABLE
        }
    }

    override fun keyExists(): Boolean = keyStore().containsAlias(alias)

    override fun createKey() {
        try {
            generate(strongBox = true)
        } catch (e: StrongBoxUnavailableException) {
            generate(strongBox = false)
        }
    }

    private fun generate(strongBox: Boolean) {
        val spec = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
            .setIsStrongBoxBacked(strongBox)
            .setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL)
            .build()
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply { init(spec) }.generateKey()
    }

    override fun deleteKey() {
        keyStore().deleteEntry(alias)
    }

    private fun key(): SecretKey = keyStore().getKey(alias, null) as? SecretKey ?: throw NoKeyException()

    override fun wrapCipher(): Cipher = guarded {
        Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key()) }
    }

    override fun unwrapCipher(wrapped: ByteArray): Cipher = guarded {
        require(wrapped.size > Wrapped.IV_LEN + 16) { "The wrapped key is damaged." }
        Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, wrapped, 0, Wrapped.IV_LEN))
        }
    }

    private inline fun <T> guarded(f: () -> T): T = try {
        f()
    } catch (e: KeyPermanentlyInvalidatedException) {
        throw KeyInvalidatedException()
    }
}
