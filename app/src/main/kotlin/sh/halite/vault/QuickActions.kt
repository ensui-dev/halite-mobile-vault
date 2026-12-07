package sh.halite.vault

import android.content.Context
import android.content.Intent
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Where the app goes next once it's unlocked: the backup screen (the reminder was tapped), or an
 * app shortcut's screen (vault.md §9). Shortcuts open behind the lock, like everything else.
 */
enum class OpenNext {
    BACKUP,
    SCAN,
    SEARCH,
    ;

    companion object {
        const val ACTION_SCAN = "sh.halite.vault.action.SCAN"
        const val ACTION_SEARCH = "sh.halite.vault.action.SEARCH"

        /** What an intent that opened the app asks for, if anything. */
        fun from(action: String?): OpenNext? = when (action) {
            BackupReminderWorker.OPEN_BACKUP -> BACKUP
            ACTION_SCAN -> SCAN
            ACTION_SEARCH -> SEARCH
            else -> null
        }

        /** Nothing to open: for hosts without shortcuts or reminders (tests). */
        val NOTHING: StateFlow<OpenNext?> = MutableStateFlow(null)
    }
}

/** The app shortcuts (vault.md §9), shown when the app icon is long-pressed. */
object QuickActions {
    /** One shortcut: its stable id, its label and the intent action it opens the app with. */
    data class Shortcut(val id: String, val label: String, val action: String)

    /** "Scan a QR code" only on a phone with a camera; "Search accounts" always. */
    fun shortcuts(hasCamera: Boolean): List<Shortcut> = buildList {
        if (hasCamera) add(Shortcut("scan", "Scan a QR code", OpenNext.ACTION_SCAN))
        add(Shortcut("search", "Search accounts", OpenNext.ACTION_SEARCH))
    }

    /** Replaces the app's dynamic shortcuts with [shortcuts]. */
    fun publish(context: Context, hasCamera: Boolean) {
        val list = shortcuts(hasCamera).mapIndexed { rank, s ->
            ShortcutInfoCompat.Builder(context, s.id)
                .setShortLabel(s.label)
                .setRank(rank)
                .setIntent(Intent(s.action).setClass(context, MainActivity::class.java))
                .build()
        }
        ShortcutManagerCompat.setDynamicShortcuts(context, list)
    }
}
