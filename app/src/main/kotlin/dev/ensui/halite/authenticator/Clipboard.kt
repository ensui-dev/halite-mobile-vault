package dev.ensui.halite.authenticator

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
