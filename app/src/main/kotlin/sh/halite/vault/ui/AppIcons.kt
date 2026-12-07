package sh.halite.vault.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.dp

/**
 * Two Phosphor 2.1.1 Regular icons (MIT, already in the licence notices through the core) that
 * the core's HaliteIcons doesn't have yet (components §10). Delete this file and use HaliteIcons
 * once a core release includes them (planned for the release after 0.3.0, with PencilSimple).
 */
internal object AppIcons {
    val MagnifyingGlass: ImageVector by lazy {
        icon(
            "MagnifyingGlass",
            "M229.66,218.34l-50.07-50.06a88.11,88.11,0,1,0-11.31,11.31l50.06,50.07a8,8,0,0,0,11.32-11.32ZM40,112a72,72,0,1,1,72,72A72.08,72.08,0,0,1,40,112Z",
        )
    }

    val DotsThreeVertical: ImageVector by lazy {
        icon(
            "DotsThreeVertical",
            "M140,128a12,12,0,1,1-12-12A12,12,0,0,1,140,128ZM128,72a12,12,0,1,0-12-12A12,12,0,0,0,128,72Zm0,112a12,12,0,1,0,12,12A12,12,0,0,0,128,184Z",
        )
    }

    /** As the core builds its icons: 24 dp on Phosphor's 256 viewport. */
    private fun icon(name: String, d: String): ImageVector =
        ImageVector.Builder(name, 24.dp, 24.dp, 256f, 256f)
            .addPath(PathParser().parsePathString(d).toNodes(), fill = SolidColor(Color.Black))
            .build()
}
