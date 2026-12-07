#!/usr/bin/env bash
# Fetches the Halite mobile core for the iOS app: the core's Swift package at the pinned tag
# (ios/CORE_VERSION), with the release's HaliteCoreFFI.xcframework and generated HaliteCore.swift,
# into ios/.core/ (ignored by git). The repository is private, so SwiftPM can't download the
# release itself: this uses git and gh with your GitHub login (CI: GH_TOKEN). Every downloaded
# file must match its SHA-256 in ios/CORE_SHA256SUMS, committed with the version, before any of
# it is used: the XCFramework and HaliteCore.swift are compiled into the app, and
# licences-rust.json is shown in it. A changed or swapped release asset stops the script.
#
#   ios/scripts/fetch-core.sh            # once, and after changing CORE_VERSION
#   HALITE_CORE_DIR=~/halite/halite-app ios/scripts/fetch-core.sh   # a local core checkout
#                                        # (after its scripts/build-apple.sh), for core work
set -euo pipefail
cd "$(dirname "$0")/.."
REPO=ensui-dev/halite-core-mobile
VERSION=$(tr -d '[:space:]' < CORE_VERSION)
OUT=.core
rm -rf "$OUT"
mkdir -p "$OUT"
# Settings › About shows the core's version (Config/Base.xcconfig includes this).
printf 'HALITE_CORE_VERSION = %s\n' "$VERSION" > "$OUT/Core.xcconfig"

if [ -n "${HALITE_CORE_DIR:-}" ]; then
  # A local core: link it as is (its apple/ must already hold the built XCFramework). Nothing
  # is downloaded, so CORE_SHA256SUMS isn't checked: you built it. Never for release builds.
  [ -d "$HALITE_CORE_DIR/apple/HaliteCoreFFI.xcframework" ] || { echo "run scripts/build-apple.sh in $HALITE_CORE_DIR first" >&2; exit 1; }
  ln -s "$(cd "$HALITE_CORE_DIR" && pwd)" "$OUT/src"
  cp "$HALITE_CORE_DIR/apple/build/licences-rust.json" "$OUT/licences-rust.json"
  printf 'HALITE_CORE_VERSION = %s-local\n' "$VERSION" > "$OUT/Core.xcconfig"
  echo "core: local checkout $HALITE_CORE_DIR"
  exit 0
fi

git -c advice.detachedHead=false clone -q --depth 1 --branch "v$VERSION" "https://github.com/$REPO.git" "$OUT/src"
gh release download "v$VERSION" --repo "$REPO" --dir "$OUT/dl" \
  --pattern HaliteCoreFFI.xcframework.zip --pattern HaliteCore.swift --pattern licences-rust.json
if ! (cd "$OUT/dl" && shasum -a 256 -c --strict ../../CORE_SHA256SUMS >/dev/null); then
  (cd "$OUT/dl" && shasum -a 256 -c ../../CORE_SHA256SUMS) >&2 || true
  echo "the v$VERSION release files don't match ios/CORE_SHA256SUMS" >&2
  rm -rf "$OUT"
  exit 1
fi
ditto -x -k "$OUT/dl/HaliteCoreFFI.xcframework.zip" "$OUT/src/apple/"
mkdir -p "$OUT/src/apple/Sources/HaliteCore"
cp "$OUT/dl/HaliteCore.swift" "$OUT/src/apple/Sources/HaliteCore/"
cp "$OUT/dl/licences-rust.json" "$OUT/licences-rust.json"
rm -rf "$OUT/dl"
echo "core: v$VERSION (every file matches CORE_SHA256SUMS)"
