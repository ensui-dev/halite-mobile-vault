#!/usr/bin/env bash
# Before a release (README): the app's minified build (R8, the release rules) on the connected
# phone, driven from outside by :releasecheck. The phone's screen lock is needed twice: the PIN
# is entered on the phone by the person running this, never passed in.
set -euo pipefail
cd "$(dirname "$0")/.."

# The check installs, clears and uninstalls sh.halite.vault.minified (never sh.halite.vault, the
# Vault people use). It's uninstalled at the end of every run, so one that's already there
# wasn't put there by this run: refuse rather than wipe it.
app=sh.halite.vault.minified
if adb shell pm list packages "$app" | grep -qx "package:$app"; then
    echo "$app is already installed on the phone. The release check clears its data and uninstalls it," >&2
    echo "so it won't run over an install it didn't make. If it's left over from an interrupted check," >&2
    echo "remove it with: adb uninstall $app" >&2
    exit 1
fi

echo "Release check on the connected phone. Keep it unlocked and on the USB cable."
echo "When the phone asks to confirm it's you (twice), enter its PIN on the phone."
exec ./gradlew :releasecheck:connectedMinifiedAndroidTest "$@"
