package sh.halite.vault

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The backup reminder's rules (DM9). */
class BackupReminderTest {
    private val day = 24L * 60 * 60 * 1000
    private val backedUp = ReminderState(lastBackupAt = 1_000 * day, changed = true, notBackedUp = 2)

    @Test fun dueOnlyAfterAMonthWithChanges() {
        assertFalse("29 days after the backup", Reminder.due(backedUp, 1_029 * day))
        assertTrue("30 days after, with changes", Reminder.due(backedUp, 1_030 * day))
        assertFalse("nothing changed", Reminder.due(backedUp.copy(changed = false), 1_100 * day))
        assertFalse("never backed up: the required first backup covers that", Reminder.due(backedUp.copy(lastBackupAt = 0), 1_100 * day))
        assertFalse("switched off", Reminder.due(backedUp.copy(enabled = false), 1_100 * day))
        assertFalse("at most once a month", Reminder.due(backedUp.copy(lastRemindedAt = 1_080 * day), 1_100 * day))
        assertTrue(Reminder.due(backedUp.copy(lastRemindedAt = 1_060 * day), 1_100 * day))
    }

    @Test fun textHasNoNames() {
        assertEquals("Back up Halite Vault" to "2 accounts aren't in your backup yet.", Reminder.text(backedUp))
        assertEquals("1 account isn't in your backup yet.", Reminder.text(backedUp.copy(notBackedUp = 1)).second)
        assertEquals("Recent changes aren't in your backup yet.", Reminder.text(backedUp.copy(notBackedUp = 0)).second)
        assertEquals("12 accounts aren't in your backup yet.", backupGap(12))
    }
}
