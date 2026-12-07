package sh.halite.vault.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.RowScope
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import dev.ensui.halite.ui.Halite
import dev.ensui.halite.ui.HaliteColors

/**
 * The secondary button (components §2): an outlined button with a `border.strong` outline and
 * an `action.primary` label. Material 3 1.4's own OutlinedButton defaults to `outlineVariant`
 * (border.subtle) and `onSurfaceVariant` (text.muted), which read as disabled on dark.
 * Disabled keeps Material's disabled colours.
 */
@Composable
fun SecondaryButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    content: @Composable RowScope.() -> Unit,
) {
    val colors = Halite.colors
    OutlinedButton(
        onClick = onClick,
        modifier = modifier,
        enabled = enabled,
        colors = ButtonDefaults.outlinedButtonColors(contentColor = SecondaryButtonColors.label(colors)),
        border = BorderStroke(
            1.dp,
            if (enabled) SecondaryButtonColors.outline(colors) else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.12f),
        ),
        content = content,
    )
}

/** The secondary button's colours, from the app's tokens (also checked for contrast in tests). */
object SecondaryButtonColors {
    fun label(c: HaliteColors) = c.actionPrimary
    fun outline(c: HaliteColors) = c.borderStrong
}
