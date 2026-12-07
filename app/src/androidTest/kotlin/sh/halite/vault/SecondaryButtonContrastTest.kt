package sh.halite.vault

import androidx.activity.ComponentActivity
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import dev.ensui.halite.ui.Halite
import dev.ensui.halite.ui.HaliteApp
import dev.ensui.halite.ui.HaliteTheme
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import sh.halite.vault.ui.SecondaryButtonColors

/**
 * The secondary button stays readable in light and dark (D20): its label 4.5:1 and its outline
 * 3:1 against the screen's background and surface, with the colours the app's theme provides.
 * (The core's per-mode colour functions are internal, so this reads them through the theme.)
 */
@RunWith(AndroidJUnit4::class)
class SecondaryButtonContrastTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private fun contrast(a: Color, b: Color): Double {
        val (hi, lo) = listOf(a.luminance().toDouble(), b.luminance().toDouble()).sortedDescending()
        return (hi + 0.05) / (lo + 0.05)
    }

    @Test fun labelAndOutlineContrast() {
        val checked = mutableListOf<String>()
        val failed = mutableListOf<String>()
        compose.setContent {
            for (dark in listOf(false, true)) {
                HaliteTheme(HaliteApp.VAULT, dark = dark) {
                    val colors = Halite.colors
                    val scheme = MaterialTheme.colorScheme
                    val mode = if (dark) "dark" else "light"
                    for ((where, bg) in listOf("background" to scheme.background, "surface" to scheme.surface)) {
                        val label = contrast(SecondaryButtonColors.label(colors), bg)
                        val outline = contrast(SecondaryButtonColors.outline(colors), bg)
                        checked += "$mode/$where"
                        if (label < 4.5) failed += "$mode label on $where: $label"
                        if (outline < 3.0) failed += "$mode outline on $where: $outline"
                    }
                }
            }
        }
        compose.waitForIdle()
        assertTrue("both modes were checked: $checked", checked.toSet().size == 4)
        assertTrue(failed.joinToString("; "), failed.isEmpty())
    }
}
