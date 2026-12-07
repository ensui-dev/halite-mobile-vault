#!/usr/bin/env python3
"""Home Screen quick actions' glyphs (vault.md §9): Phosphor qr-code and magnifying-glass, Regular,
as template SVGs in the app's asset catalog. iOS draws quick-action icons only from images in the
app's bundle (UIApplicationShortcutIcon(templateImageName:)), so they're generated from HaliteUI's
paths in the pinned core: run scripts/fetch-core.sh first, then this, and commit the result."""
import json, os, re, sys

here = os.path.dirname(os.path.abspath(__file__))
ios = os.path.dirname(here)
icons = open(os.path.join(ios, ".core/src/apple/Sources/HaliteUI/HaliteIcons.swift")).read()
assets = os.path.join(ios, "HaliteVault/Assets.xcassets")

def paths(name):
    m = re.search(r"public static let %s = HaliteIcon\(.*?\n    \]\)" % name, icons, re.S)
    if not m:
        sys.exit("no icon %s in HaliteIcons.swift" % name)
    return re.findall(r'\.init\(evenOdd: (true|false), "([^"]+)"\)', m.group(0))

def write(asset, name):
    d = os.path.join(assets, asset + ".imageset")
    os.makedirs(d, exist_ok=True)
    body = "".join('<path fill="#000"%s d="%s"/>' % (' fill-rule="evenodd"' if eo == "true" else "", p)
                   for eo, p in paths(name))
    with open(os.path.join(d, asset + ".svg"), "w") as f:
        f.write('<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">%s</svg>\n' % body)
    with open(os.path.join(d, "Contents.json"), "w") as f:
        json.dump({"images": [{"filename": asset + ".svg", "idiom": "universal"}],
                   "info": {"author": "xcode", "version": 1},
                   "properties": {"preserves-vector-representation": True, "template-rendering-intent": "template"}},
                  f, indent=2)
        f.write("\n")

os.makedirs(assets, exist_ok=True)
with open(os.path.join(assets, "Contents.json"), "w") as f:
    json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
    f.write("\n")
write("QuickActionScan", "qrCode")
write("QuickActionSearch", "magnifyingGlass")
