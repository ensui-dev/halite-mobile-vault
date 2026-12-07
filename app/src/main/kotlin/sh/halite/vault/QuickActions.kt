package sh.halite.vault

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import androidx.compose.ui.graphics.asAndroidPath
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.VectorGroup
import androidx.compose.ui.graphics.vector.VectorPath
import androidx.compose.ui.graphics.vector.toPath
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import sh.halite.ui.HaliteApp
import sh.halite.ui.HaliteIcons
import sh.halite.ui.HaliteMode
import sh.halite.ui.haliteColors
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
    /** One shortcut: its stable id, its label, the intent action it opens the app with, and its glyph. */
    data class Shortcut(val id: String, val label: String, val action: String, val glyph: ImageVector)

    /** "Scan a QR code" only on a phone with a camera; "Search accounts" always. */
    fun shortcuts(hasCamera: Boolean): List<Shortcut> = buildList {
        if (hasCamera) add(Shortcut("scan", "Scan a QR code", OpenNext.ACTION_SCAN, HaliteIcons.QrCode))
        add(Shortcut("search", "Search accounts", OpenNext.ACTION_SEARCH, HaliteIcons.MagnifyingGlass))
    }

    /** An adaptive icon's full size, and the glyph's size inside it (the visible part is 72dp). */
    private const val ICON_DP = 108f
    private const val GLYPH_DP = 40f

    /**
     * [glyph] drawn as an adaptive shortcut icon: the glyph in action.primary on surface.page, both
     * from the light theme in every mode, like the app icon (vault.md §9).
     */
    fun icon(context: Context, glyph: ImageVector): Bitmap {
        val colors = haliteColors(HaliteApp.VAULT, HaliteMode.LIGHT)
        val size = (ICON_DP * context.resources.displayMetrics.density).toInt()
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.drawColor(colors.surfacePage.toArgb())
        val glyphPx = size * GLYPH_DP / ICON_DP
        canvas.translate((size - glyphPx) / 2, (size - glyphPx) / 2)
        canvas.scale(glyphPx / glyph.viewportWidth, glyphPx / glyph.viewportHeight)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = colors.actionPrimary.toArgb() }
        draw(canvas, glyph.root, paint)
        return bitmap
    }

    /** Fills the group's paths (the core's icons are filled paths, without transforms). */
    private fun draw(canvas: Canvas, group: VectorGroup, paint: Paint) {
        for (node in group) when (node) {
            is VectorGroup -> draw(canvas, node, paint)
            is VectorPath -> {
                val path = node.pathData.toPath()
                path.fillType = node.pathFillType
                canvas.drawPath(path.asAndroidPath(), paint)
            }
        }
    }

    /** Replaces the app's dynamic shortcuts with [shortcuts]. */
    fun publish(context: Context, hasCamera: Boolean) {
        val list = shortcuts(hasCamera).mapIndexed { rank, s ->
            ShortcutInfoCompat.Builder(context, s.id)
                .setShortLabel(s.label)
                .setRank(rank)
                .setIcon(IconCompat.createWithAdaptiveBitmap(icon(context, s.glyph)))
                .setIntent(Intent(s.action).setClass(context, MainActivity::class.java))
                .build()
        }
        ShortcutManagerCompat.setDynamicShortcuts(context, list)
    }
}
