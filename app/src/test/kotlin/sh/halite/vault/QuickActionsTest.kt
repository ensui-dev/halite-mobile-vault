package sh.halite.vault

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class QuickActionsTest {
    @Test fun scanOnlyWithACamera() {
        assertEquals(
            listOf("Scan a QR code", "Search accounts"),
            QuickActions.shortcuts(hasCamera = true).map { it.label },
        )
        assertEquals(listOf("Search accounts"), QuickActions.shortcuts(hasCamera = false).map { it.label })
    }

    @Test fun eachShortcutOpensItsScreen() {
        for (s in QuickActions.shortcuts(hasCamera = true)) {
            assertEquals(s.label, if (s.id == "scan") OpenNext.SCAN else OpenNext.SEARCH, OpenNext.from(s.action))
        }
        assertEquals(OpenNext.BACKUP, OpenNext.from(BackupReminderWorker.OPEN_BACKUP))
        assertNull(OpenNext.from("android.intent.action.MAIN"))
        assertNull(OpenNext.from(null))
    }
}
