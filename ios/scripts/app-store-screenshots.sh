#!/usr/bin/env bash
# The App Store screenshots (vault.md §12), on a Mac with Xcode:
#   ios/scripts/app-store-screenshots.sh [--size 6.9 | 6.3] [output folder]
# Runs the AppStoreScreenshots UI test (a Debug build on a throwaway demo vault, never the real
# one) on the simulator for the size in en-GB, dark appearance, default text size, status bar at 9:41 with
# full signal and battery and no carrier, then composes each capture into a PNG with its caption
# (compose-app-store-screenshot.swift):
#   6.9 (default): iPhone 17 Pro Max, 1320 × 2868, in build/app-store-screenshots;
#   6.3: iPhone 17 Pro, 1206 × 2622 (App Store Connect's 6.1"/6.3" slot), in
#        build/app-store-screenshots-6.3, the same layout scaled by 1206 / 1320, with six of the
#        seven demo accounts.
#
# The frames, in the listing's order (vault.md §12): 1 Accounts, 2 Locked, 3 Back up, 4 Add
# account, 5 Check backup file, all in dark appearance. (The AutoFill sheet over Safari isn't one:
# the simulator can't open the demo site without changing the Mac's name resolution.)
set -euo pipefail
cd "$(dirname "$0")/.."
SIZE=6.9
if [ "${1:-}" = --size ]; then SIZE=${2:?--size needs 6.9 or 6.3}; shift 2; fi
case "$SIZE" in
  6.9) NAME="iPhone 17 Pro Max"; OUT=${1:-build/app-store-screenshots} ;;
  # 6.3": six accounts, so the last visible row isn't half under [Add account] (§12).
  6.3) NAME="iPhone 17 Pro"; OUT=${1:-build/app-store-screenshots-6.3}; export TEST_RUNNER_HALITE_DEMO_ACCOUNTS=6 ;;
  *) echo "usage: $0 [--size 6.9 | 6.3] [output folder]" >&2; exit 64 ;;
esac
D=$(xcrun simctl list devices available | grep -m1 -F "$NAME (" | grep -oE "[0-9A-F-]{36}")
[ -n "$D" ] || { echo "No $NAME simulator: add one in Xcode › Devices and Simulators." >&2; exit 1; }
MASK=$(plutil -extract framebufferMask raw \
  "/Library/Developer/CoreSimulator/Profiles/DeviceTypes/$NAME.simdevicetype/Contents/Resources/profile.plist")
MASK="/Library/Developer/CoreSimulator/Profiles/DeviceTypes/$NAME.simdevicetype/Contents/Resources/$MASK.pdf"

xcrun simctl boot "$D" 2>/dev/null || true
xcrun simctl bootstatus "$D" -b >/dev/null
# Face ID enrolled, so Locked says "Unlock with Face ID or your passcode." (no face is matched:
# the demo vault never opens again once locked).
xcrun simctl spawn "$D" notifyutil -s com.apple.BiometricKit.enrollmentChanged 1
xcrun simctl spawn "$D" notifyutil -p com.apple.BiometricKit.enrollmentChanged
xcrun simctl ui "$D" appearance dark
xcrun simctl ui "$D" content_size large
xcrun simctl status_bar "$D" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --operatorName "" --batteryState discharging --batteryLevel 100
trap 'xcrun simctl status_bar "$D" clear' EXIT
xcrun simctl uninstall "$D" sh.halite.vault 2>/dev/null || true
# Something on the pasteboard, so Add account's paste button draws active, not greyed out (frame 3).
# Plain words, not a setup link: nothing reads it.
printf 'Halite Vault' | xcrun simctl pbcopy "$D"

RESULT=build/app-store-screenshots.xcresult
rm -rf "$RESULT" "$OUT" build/app-store-captures
X=(-project HaliteVault.xcodeproj -scheme HaliteVault -configuration Debug -destination "id=$D" -derivedDataPath build/dd)
xcodebuild build-for-testing "${X[@]}"
# TEST_RUNNER_ variables reach the test process without the prefix.
TEST_RUNNER_HALITE_APP_STORE_SCREENSHOTS=1 xcodebuild test-without-building "${X[@]}" \
  -resultBundlePath "$RESULT" -only-testing:HaliteVaultUITests/AppStoreScreenshots/testAppStoreScreenshots

mkdir -p build/app-store-captures "$OUT"
xcrun xcresulttool export attachments --path "$RESULT" --output-path build/app-store-captures >/dev/null
# manifest.json names each exported file after its attachment ("1-accounts" and so on).
captures() {
  python3 - "$1" <<'EOF'
import json, sys
for test in json.load(open(sys.argv[1] + "/manifest.json")):
    for a in test["attachments"]:
        print(a["suggestedHumanReadableName"].split("_")[0] + "\t" + a["exportedFileName"])
EOF
}
compose() { # name caption
  local file
  file=$(captures build/app-store-captures | awk -F'\t' -v n="$1" '$1 == n { print $2; exit }')
  [ -n "$file" ] || { echo "The test made no $1 capture." >&2; exit 1; }
  swift scripts/compose-app-store-screenshot.swift "build/app-store-captures/$file" "$2" "$MASK" "$OUT/$1.png" dark
}
compose 1-accounts "Your two-factor codes at a glance"
compose 2-locked "Opens with Face ID or passcode"
compose 3-backup "Encrypted backups that you keep"
compose 4-add "Add by link or setup key"
compose 5-check "Check your backup any time"
echo "Screenshots in $OUT."
