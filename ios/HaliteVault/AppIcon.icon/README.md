# AppIcon.icon

Halite Vault's app icon, as an Icon Composer document (iOS 26 builds the light, dark, tinted and
clear icons from it).

The four SVGs in `Assets/` are the approved "glyph in the cube" mark (MARKS-5), copied unchanged from
the design repository, `ux/web` branch, `web/proposals/marks/working/ios/` at commit
`a9cab1c128670c227a19f429fe2d8323d041fdd0`, renamed to the names this document has always used:

| Layer | Light | Dark | Source |
|---|---|---|---|
| Cube (front: the faces and the glyph, the window transparent) | `vault-foreground.svg` | `vault-foreground-dark.svg` | `vault-1024-foreground(-dark).svg` |
| Tile (back: the accent fill) | `vault-background.svg` | `vault-background-dark.svg` | `vault-1024-background(-dark).svg` |

The SVGs draw the 108 × 108 mark grid at 1024 × 1024, so `icon.json` places them at scale 1: the whole
grid fills the icon. The front group keeps the system's glass, so it treats the cube as one object; the
tile has none. Tinted and clear are derived by the system from the layers.
