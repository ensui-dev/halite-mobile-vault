# AppIcon.icon

Halite Vault's app icon, as an Icon Composer document (iOS 26 builds the light, dark, tinted and
clear icons from it).

The four SVGs in `Assets/` are the design's working "va" mark, copied unchanged from the design
repository, `ux/web` branch, `web/proposals/marks/working/svg/` at commit
`c142739328c4b50ead7f82637c35a2d4bda3a8ef`:

| Layer | Light | Dark |
|---|---|---|
| Glyph (front) | `vault-foreground.svg` | `vault-foreground-dark.svg` |
| Tile (back) | `vault-background.svg` | `vault-background-dark.svg` |

The SVGs are 108 × 108 (the shared mark grid); `icon.json` scales them by 1024 / 108 to fill the
icon. A final mark later is a file swap: replace the four SVGs with the same names and grid.
Tinted and clear are derived by the system from the layers.
