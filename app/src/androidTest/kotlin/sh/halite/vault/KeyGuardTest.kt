package sh.halite.vault

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * The real Keystore (DM29): the vault key and the enrolment canary can be made on this phone,
 * and with no fingerprint or face change the canary says nothing changed. (A real change needs a
 * person to enrol a finger, so that case is checked by hand.)
 */
@RunWith(AndroidJUnit4::class)
class KeyGuardTest {
    private val guard = AndroidKeyGuard(InstrumentationRegistry.getInstrumentation().targetContext)

    @After fun clean() = guard.deleteKey()

    @Test fun theCanarySaysNothingChangedUntilItDoes() {
        guard.createKey()
        assertTrue(guard.keyExists())
        assertFalse(guard.enrolmentChanged())
        guard.renewEnrolmentCheck()
        assertFalse(guard.enrolmentChanged())
        // With no canary yet (a vault from before it), one is made and nothing counts as changed.
        java.security.KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.deleteEntry("halite-vault-enrolment")
        assertFalse(guard.enrolmentChanged())
        assertFalse("and it's there now", guard.enrolmentChanged())
    }
}
