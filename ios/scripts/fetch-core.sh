#!/usr/bin/env bash
# Fetches the Halite mobile core for the iOS app: the core's Swift package at the pinned tag
# (ios/CORE_VERSION), with the release's HaliteCoreFFI.xcframework and generated HaliteCore.swift,
# into ios/.core/ (ignored by git). The repository is private, so SwiftPM can't download the
# release itself: this uses git and gh with your GitHub login (CI: GH_TOKEN). The XCFramework's
# checksum must equal ios/CORE_CHECKSUM, committed with the version, so a changed asset fails.
#
#   ios/scripts/fetch-core.sh            # once, and after changing CORE_VERSION
#   HALITE_CORE_DIR=~/halite/halite-app ios/scripts/fetch-core.sh   # a local core checkout
#                                        # (after its scripts/build-apple.sh), for core work
set -euo pipefail
cd "$(dirname "$0")/.."
REPO=ensui-dev/halite-mobile-core
VERSION=$(tr -d '[:space:]' < CORE_VERSION)
WANT=$(tr -d '[:space:]' < CORE_CHECKSUM)
OUT=.core
rm -rf "$OUT"
mkdir -p "$OUT"

if [ -n "${HALITE_CORE_DIR:-}" ]; then
  # A local core: link it as is (its apple/ must already hold the built XCFramework).
  [ -d "$HALITE_CORE_DIR/apple/HaliteCoreFFI.xcframework" ] || { echo "run scripts/build-apple.sh in $HALITE_CORE_DIR first" >&2; exit 1; }
  ln -s "$(cd "$HALITE_CORE_DIR" && pwd)" "$OUT/src"
  cp "$HALITE_CORE_DIR/apple/build/licences-rust.json" "$OUT/licences-rust.json"
  echo "core: local checkout $HALITE_CORE_DIR"
  exit 0
fi

git -c advice.detachedHead=false clone -q --depth 1 --branch "v$VERSION" "https://github.com/$REPO.git" "$OUT/src"
gh release download "v$VERSION" --repo "$REPO" --dir "$OUT/dl" \
  --pattern HaliteCoreFFI.xcframework.zip --pattern HaliteCore.swift --pattern licences-rust.json
GOT=$(swift package compute-checksum "$OUT/dl/HaliteCoreFFI.xcframework.zip")
if [ "$GOT" != "$WANT" ]; then
  echo "HaliteCoreFFI.xcframework.zip for v$VERSION has checksum $GOT, not $WANT (ios/CORE_CHECKSUM)" >&2
  exit 1
fi
ditto -x -k "$OUT/dl/HaliteCoreFFI.xcframework.zip" "$OUT/src/apple/"
mkdir -p "$OUT/src/apple/Sources/HaliteCore"
cp "$OUT/dl/HaliteCore.swift" "$OUT/src/apple/Sources/HaliteCore/"
cp "$OUT/dl/licences-rust.json" "$OUT/licences-rust.json"
rm -rf "$OUT/dl"
echo "core: v$VERSION (checksum verified)"
