#!/usr/bin/env bash
# Runs the UI tests in an iOS simulator with Face ID enrolled, matching every prompt.
#   ios/scripts/ui-test.sh [simulator name, default "iPhone 17 Pro"]
set -euo pipefail
cd "$(dirname "$0")/.."
NAME=${1:-iPhone 17 Pro}
D=$(xcrun simctl list devices available | grep -m1 -F "$NAME (" | grep -oE "[0-9A-F-]{36}")
xcrun simctl boot "$D" 2>/dev/null || true
xcrun simctl bootstatus "$D" -b >/dev/null
xcrun simctl spawn "$D" notifyutil -s com.apple.BiometricKit.enrollmentChanged 1
xcrun simctl spawn "$D" notifyutil -p com.apple.BiometricKit.enrollmentChanged
xcrun simctl uninstall "$D" sh.halite.vault 2>/dev/null || true
# Match the face when the test asks, by putting this marker on the simulator's pasteboard
# (VaultFlowUITests.matchFace); a second later, so the system prompt is up.
MARK="halite-ui-test: match face"
( while sleep 1; do
    if [ "$(xcrun simctl pbpaste "$D" 2>/dev/null)" = "$MARK" ]; then
      printf '' | xcrun simctl pbcopy "$D"
      sleep 1
      xcrun simctl spawn "$D" notifyutil -p com.apple.BiometricKit_Sim.pearl.match
    fi
  done ) &
MATCHER=$!
trap 'kill $MATCHER 2>/dev/null' EXIT
# The second test restores on a fresh install the backup the first one saved to Files, so the
# app is deleted between them (Files keeps the backup).
X=(-project HaliteVault.xcodeproj -scheme HaliteVault -destination "id=$D" -derivedDataPath build/dd)
xcodebuild build-for-testing "${X[@]}"
xcodebuild test-without-building "${X[@]}" -only-testing:HaliteVaultUITests/VaultFlowUITests/testA_SetUpAddAnAccountBackUpLockAndUnlock
xcrun simctl uninstall "$D" sh.halite.vault
xcodebuild test-without-building "${X[@]}" -only-testing:HaliteVaultUITests/VaultFlowUITests/testB_RestoreOnAFreshInstall
