#!/usr/bin/env bash
# Before a release (README): the app's minified build (R8, the release rules) on the connected
# phone, driven from outside by :releasecheck. The phone's screen lock is needed twice: the PIN
# is entered on the phone by the person running this, never passed in.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "Release check on the connected phone. Keep it unlocked and on the USB cable."
echo "When the phone asks to confirm it's you (twice), enter its PIN on the phone."
exec ./gradlew :releasecheck:connectedMinifiedAndroidTest "$@"
