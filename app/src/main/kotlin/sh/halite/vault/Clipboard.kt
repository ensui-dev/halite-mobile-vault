package sh.halite.vault

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.PersistableBundle

/** Copies a code, marked sensitive so the system doesn't show it in clipboard previews. */
fun copySensitive(context: Context, text: String) {
    val clip = ClipData.newPlainText("Code", text)
    clip.description.extras = PersistableBundle().apply { putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true) }
    context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
}

/** The clipboard's text, if any (for the Paste button). */
fun pasteText(context: Context): String? =
    context.getSystemService(ClipboardManager::class.java).primaryClip?.getItemAt(0)?.coerceToText(context)?.toString()

/** Copies text that isn't secret (the app's version, for a bug report). */
fun copyPlain(context: Context, label: String, text: String) {
    context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText(label, text))
}
