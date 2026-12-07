package sh.halite.vault.ui

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf

/** Settings → Appearance (vault.md §8; D3: the system's by default). */
enum class Appearance(val label: String) { SYSTEM("System"), LIGHT("Light"), DARK("Dark") }

/**
 * The display settings, kept on this phone (not secrets: the vault holds those). Compose state, so
 * a change shows at once; each change is saved.
 */
class AppPrefs(context: Context) {
    private val prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)

    var appearance by mutableStateOf(
        Appearance.entries.firstOrNull { it.name == prefs.getString(APPEARANCE, null) } ?: Appearance.SYSTEM,
    )
        private set

    /** "Shows codes only when you ask." */
    var hideCodes by mutableStateOf(prefs.getBoolean(HIDE_CODES, false))
        private set

    fun changeAppearance(a: Appearance) {
        appearance = a
        prefs.edit().putString(APPEARANCE, a.name).apply()
    }

    fun changeHideCodes(on: Boolean) {
        hideCodes = on
        prefs.edit().putBoolean(HIDE_CODES, on).apply()
    }

    /** The camera was refused at least once (a real refusal, not a dismissed dialog). */
    var cameraRefused: Boolean
        get() = prefs.getBoolean(CAMERA_REFUSED, false)
        set(value) = prefs.edit().putBoolean(CAMERA_REFUSED, value).apply()

    private companion object {
        const val APPEARANCE = "appearance"
        const val HIDE_CODES = "hide-codes"
        const val CAMERA_REFUSED = "camera-refused"
    }
}

/** The app's [AppPrefs], provided at the root. */
val LocalAppPrefs = staticCompositionLocalOf<AppPrefs> { error("No AppPrefs provided.") }
