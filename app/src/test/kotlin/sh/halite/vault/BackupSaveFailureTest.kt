package sh.halite.vault

import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Test

/** vault.md §6: the two named reasons only when the system reports exactly that. */
class BackupSaveFailureTest {
    /** Stands in for android.system.ErrnoException (the phone's errno carrier). */
    private class Errno(val code: Int) : Exception("system text, errno $code")
    private val errno = { e: Throwable -> (e as? Errno)?.code }

    private fun sentence(e: Throwable?) = BackupSaveFailure.sentence(e, errno)

    @Test fun noStreamOrAnUnknownErrorGetsTheGeneralSentence() {
        assertEquals(BackupSaveFailure.GENERAL, sentence(null))
        assertEquals(BackupSaveFailure.GENERAL, sentence(IOException("write failed: EIO", Errno(5))))
        // Never guessed from the system's words.
        assertEquals(BackupSaveFailure.GENERAL, sentence(IOException("No space left on device")))
    }

    @Test fun outOfSpace() {
        assertEquals(BackupSaveFailure.NO_SPACE, sentence(IOException("write failed", Errno(28))))
        assertEquals("over quota", BackupSaveFailure.NO_SPACE, sentence(IOException(Errno(122))))
    }

    @Test fun noPermissionToWriteThere() {
        assertEquals(BackupSaveFailure.NO_PERMISSION, sentence(SecurityException("Permission Denial: …")))
        assertEquals(BackupSaveFailure.NO_PERMISSION, sentence(java.io.FileNotFoundException("open failed").initCause(Errno(13))))
        assertEquals(BackupSaveFailure.NO_PERMISSION, sentence(IOException(Errno(1))))
    }
}
