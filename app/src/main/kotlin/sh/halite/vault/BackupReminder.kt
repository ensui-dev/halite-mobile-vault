package sh.halite.vault

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.util.concurrent.TimeUnit

/**
 * The monthly backup reminder (owner decision DM9): a local notification (Halite Vault has
 * no server), on by default, at most once a month, only when accounts changed since the last
 * backup and that backup is over 30 days old. No account names in it.
 *
 * The reminder is checked in the background while the vault is locked, so it can't open the
 * vault: the app keeps this small state up to date whenever the vault is open (when the last
 * backup was made, which account ids it held, how many aren't in it). Ids are numbers, not
 * names or secrets.
 */
data class ReminderState(
    val enabled: Boolean = true,
    /** When the last backup was saved (ms); 0 = never. */
    val lastBackupAt: Long = 0,
    /** The account ids in that backup. */
    val backedUp: Set<Long> = emptySet(),
    /** Accounts changed since the last backup (any change marks it, even a rename or a delete). */
    val changed: Boolean = false,
    /** Accounts not in the last backup. */
    val notBackedUp: Int = 0,
    /** When the last reminder was shown (ms); 0 = never. */
    val lastRemindedAt: Long = 0,
    /** Whether the notification permission was asked about (once, after the first backup). */
    val askedNotifications: Boolean = false,
)

const val MONTH_MS = 30L * 24 * 60 * 60 * 1000

object Reminder {
    /** Whether a reminder is due now. */
    fun due(s: ReminderState, now: Long): Boolean =
        s.enabled && s.changed && s.lastBackupAt > 0 &&
            now - s.lastBackupAt >= MONTH_MS && now - s.lastRemindedAt >= MONTH_MS

    /** The notification's title and text (no account names). */
    fun text(s: ReminderState): Pair<String, String> = "Back up Halite Vault" to backupGap(s.notBackedUp)
}

/**
 * What isn't in the backup, said the same way in the reminder, the Accounts banner and
 * Settings: "2 accounts aren't in your backup yet."; with none new (only renames or
 * deletions), "Recent changes aren't in your backup yet."
 */
fun backupGap(notBackedUp: Int): String = when (notBackedUp) {
    0 -> "Recent changes aren't in your backup yet."
    1 -> "1 account isn't in your backup yet."
    else -> "$notBackedUp accounts aren't in your backup yet."
}

/** Where the reminder state lives; [PrefsReminderStore] on the device, a fake in tests. */
interface ReminderStore {
    fun load(): ReminderState
    fun save(state: ReminderState)
}

/** In the app's private preferences (never in Android backups: allowBackup is off). */
class PrefsReminderStore(context: Context) : ReminderStore {
    private val prefs = context.getSharedPreferences("backup-reminder", Context.MODE_PRIVATE)

    override fun load() = ReminderState(
        enabled = prefs.getBoolean("enabled", true),
        lastBackupAt = prefs.getLong("lastBackupAt", 0),
        backedUp = prefs.getStringSet("backedUp", emptySet())!!.mapNotNull { it.toLongOrNull() }.toSet(),
        changed = prefs.getBoolean("changed", false),
        notBackedUp = prefs.getInt("notBackedUp", 0),
        lastRemindedAt = prefs.getLong("lastRemindedAt", 0),
        askedNotifications = prefs.getBoolean("askedNotifications", false),
    )

    override fun save(state: ReminderState) {
        prefs.edit()
            .putBoolean("enabled", state.enabled)
            .putLong("lastBackupAt", state.lastBackupAt)
            .putStringSet("backedUp", state.backedUp.map { it.toString() }.toSet())
            .putBoolean("changed", state.changed)
            .putInt("notBackedUp", state.notBackedUp)
            .putLong("lastRemindedAt", state.lastRemindedAt)
            .putBoolean("askedNotifications", state.askedNotifications)
            .apply()
    }
}

/** Checks once a day whether the reminder is due, and shows it. */
class BackupReminderWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val store = PrefsReminderStore(applicationContext)
        val state = store.load()
        val now = System.currentTimeMillis()
        if (Reminder.due(state, now) && show(applicationContext, state)) {
            store.save(state.copy(lastRemindedAt = now))
        }
        return Result.success()
    }

    companion object {
        const val CHANNEL = "backup-reminders"
        const val NOTIFICATION_ID = 1
        const val OPEN_BACKUP = "sh.halite.vault.OPEN_BACKUP"

        /** Schedules the daily check (kept if already scheduled); called at every launch. */
        fun schedule(context: Context) {
            val work = PeriodicWorkRequestBuilder<BackupReminderWorker>(1, TimeUnit.DAYS).build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork("backup-reminder", ExistingPeriodicWorkPolicy.KEEP, work)
        }

        /** Whether the app may post notifications (the permission on Android 13+, and not turned off). */
        fun allowed(context: Context): Boolean = NotificationManagerCompat.from(context).areNotificationsEnabled()

        /** Whether the system's notification prompt can be shown: Android 13+, and not allowed yet. */
        fun canAsk(context: Context): Boolean =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED

        /** Shows the reminder; false if notifications aren't allowed. */
        fun show(context: Context, state: ReminderState): Boolean {
            if (context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return false
            if (!allowed(context)) return false // turned off in the system settings
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Backup reminders", NotificationManager.IMPORTANCE_DEFAULT),
            )
            val open = Intent(context, MainActivity::class.java).setAction(OPEN_BACKUP).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            val tap = PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val (title, text) = Reminder.text(state)
            val notification = NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_notification)
                .setColor(context.getColor(R.color.ic_launcher_background)) // the mark's tile, slate-teal
                .setContentTitle(title)
                .setContentText(text)
                .setContentIntent(tap)
                .setAutoCancel(true)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC) // no account names in it
                .build()
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, notification)
            return true
        }

        /** The backup is done: no reminder waiting any more (one notification per thing, removed when resolved). */
        fun dismiss(context: Context) {
            NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
        }
    }
}
