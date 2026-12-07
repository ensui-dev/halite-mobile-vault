package sh.halite.vault

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import sh.halite.core.CoreException

class RestoreHintTest {
    private val wrong = CoreException.WrongPassphrase("That passphrase doesn't open this backup.")
    private val notABackup = CoreException.Backup("That file isn't a Halite Vault backup.")

    @Test fun fromTheSecondWrongPassphraseOnTheSameFile() {
        val h = RestoreHint()
        h.fileChosen()
        assertFalse("the first time, only the sentence", h.failed(wrong))
        assertTrue(h.failed(wrong))
        assertTrue(h.failed(wrong))
    }

    @Test fun anotherFileStartsAgain() {
        val h = RestoreHint()
        h.fileChosen()
        h.failed(wrong)
        assertTrue(h.failed(wrong))
        h.fileChosen()
        assertFalse(h.failed(wrong))
        assertTrue(h.failed(wrong))
    }

    @Test fun onlyForAWrongPassphraseByKindNotWords() {
        val h = RestoreHint()
        h.fileChosen()
        assertFalse(h.failed(notABackup))
        assertFalse(h.failed(notABackup))
        h.failed(wrong)
        assertFalse("other errors don't show it", h.failed(notABackup))
        // The kind counts, whatever the sentence says.
        assertTrue(h.failed(CoreException.WrongPassphrase("any words")))
    }
}
