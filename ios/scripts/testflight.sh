#!/usr/bin/env bash
# Archives Halite Vault from a clean tree of main and, with --upload, sends it to TestFlight.
#
#   HALITE_MAC=<ssh host> ios/scripts/testflight.sh [--upload | --export] [--ref <git ref>]
#
# Runs where the git checkout is: it checks the ref is origin/main (or the --ref given), ships
# exactly that tree (git archive: no local changes, nothing ignored) to a fresh folder on the
# Mac, and runs the rest there over SSH:
#   1. fetch the pinned core (fetch-core.sh checks its digests);
#   2. archive the Release build (signed for development, as Xcode does for archives);
#   3. check the archive's version and build match VERSION, and its core matches CORE_VERSION;
#   4. without --upload or --export, stop: the archive stays on the Mac for a look;
#   5. with --upload, refuse a build number already uploaded (the Mac keeps a list), then export
#      for App Store Connect and upload in one step (xcodebuild -exportArchive, destination
#      upload); with --export, the same export kept on the Mac (destination export), as a check
#      before a first upload: it says who signed the app and the extension, with which profiles.
#      The export signs by hand: the Apple Distribution identity in the halite-signing keychain
#      (setup-distribution-certificate.sh) and the App Store profiles named in testflight.env,
#      installed on the Mac (the API key isn't Admin, so Xcode can't make them or sign in the
#      cloud).
# The signing keychain is unlocked for the archive and export, and locked again on exit.
#
# On the Mac, ~/.halite-signing/testflight.env (never committed) gives:
#   HALITE_TEAM=<team ID>  ASC_KEY_ID=<key ID>  ASC_ISSUER=<issuer ID>
#   HALITE_PROFILE_APP=<App Store profile name for sh.halite.vault>
#   HALITE_PROFILE_AUTOFILL=<App Store profile name for sh.halite.vault.autofill>
# and the key itself sits at ~/.appstoreconnect/private_keys/AuthKey_<key ID>.p8.
set -euo pipefail

if [ "${1:-}" = "--on-mac" ]; then
  # ---- On the Mac, in the shipped tree's ios/ folder ----
  UPLOAD=$2
  cd "$(dirname "$0")/.."
  # fetch-core.sh needs gh, which may be installed per user (no Homebrew on the Mac).
  export PATH="$HOME/.local/bin:$PATH"
  # shellcheck disable=SC1090
  [ -f ~/.halite-signing/testflight.env ] && source ~/.halite-signing/testflight.env
  : "${HALITE_TEAM:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER:?}"
  KEY=~/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8
  [ -f "$KEY" ] || { echo "testflight: no App Store Connect key at $KEY" >&2; exit 2; }
  AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY"
        -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER")

  version() { sed -nE "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*([^[:space:]]+).*/\1/p" ../VERSION; }
  WANT_VERSION=$(version MARKETING_VERSION)
  WANT_BUILD=$(version CURRENT_PROJECT_VERSION)
  WANT_CORE=$(tr -d '[:space:]' < CORE_VERSION)
  UPLOADED=~/.halite-signing/uploaded-builds
  if [ "$UPLOAD" = yes ] && grep -qx "$WANT_VERSION ($WANT_BUILD)" "$UPLOADED" 2>/dev/null; then
    echo "testflight: $WANT_VERSION ($WANT_BUILD) was uploaded before; raise CURRENT_PROJECT_VERSION in VERSION" >&2
    exit 3
  fi

  scripts/fetch-core.sh

  # The app icon must have a real dark variant: Icon Composer's own renderer draws the Default and
  # Dark renditions, and their average colours must differ clearly. (A dark specialization that
  # doesn't apply leaves the same art, with only the system's dark edge lighting: under 5 of 255.)
  ICTOOL="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
  ICONS=$(mktemp -d)
  for r in Default Dark; do
    "$ICTOOL" HaliteVault/AppIcon.icon --export-image --output-file "$ICONS/$r.png" --platform iOS \
      --rendition "$r" --width 64 --height 64 --scale 1 >/dev/null
    sips -s format bmp -z 1 1 "$ICONS/$r.png" --out "$ICONS/$r.bmp" >/dev/null
  done
  if ! python3 - "$ICONS/Default.bmp" "$ICONS/Dark.bmp" <<'PY'
import struct, sys
def average(path):  # the one pixel of a 1 x 1 BMP, as (blue, green, red)
    data = open(path, "rb").read()
    return data[struct.unpack_from("<I", data, 10)[0]:][:3]
light, dark = (average(p) for p in sys.argv[1:3])
sys.exit(0 if max(abs(a - b) for a, b in zip(light, dark)) >= 20 else 1)
PY
  then
    rm -rf "$ICONS"
    echo "testflight: the app icon's dark rendition looks the same as the light one (AppIcon.icon)" >&2
    exit 7
  fi
  rm -rf "$ICONS"

  KC=~/Library/Keychains/halite-signing.keychain-db
  trap 'security lock-keychain "$KC"' EXIT
  # The password on stdin, never in argv (where ps would show it). `security` reads a terminal
  # instead when there is one, so it runs detached from any (setsid).
  perl -MPOSIX -e 'POSIX::setsid() or die "setsid: $!\n"; exec @ARGV' -- \
    security unlock-keychain "$KC" < ~/.halite-signing/keychain-password 2>/dev/null

  ARCHIVE=build/HaliteVault.xcarchive
  xcodebuild archive -project HaliteVault.xcodeproj -scheme HaliteVault -configuration Release \
    -destination generic/platform=iOS -archivePath "$ARCHIVE" -derivedDataPath build/dd \
    DEVELOPMENT_TEAM="$HALITE_TEAM" "${AUTH[@]}"

  PLIST="$ARCHIVE/Products/Applications/HaliteVault.app/Info.plist"
  got() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST"; }
  GOT="$(got CFBundleShortVersionString) ($(got CFBundleVersion)), core $(got HaliteCoreVersion)"
  WANT="$WANT_VERSION ($WANT_BUILD), core $WANT_CORE"
  if [ "$GOT" != "$WANT" ]; then
    echo "testflight: the archive is $GOT, VERSION and CORE_VERSION say $WANT" >&2
    exit 4
  fi
  APPEX="$ARCHIVE/Products/Applications/HaliteVault.app/PlugIns/HaliteVaultAutoFill.appex/Info.plist"
  EXT="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APPEX") ($(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APPEX"))"
  [ "$EXT" = "$WANT_VERSION ($WANT_BUILD)" ] || { echo "testflight: the AutoFill extension is $EXT" >&2; exit 4; }
  echo "testflight: archived Halite Vault $WANT in $PWD/$ARCHIVE"

  if [ "$UPLOAD" = no ]; then echo "testflight: not uploaded (no --upload)"; exit 0; fi
  if ! security find-identity -v -p codesigning "$KC" | grep -q '"Apple Distribution:'; then
    echo "testflight: no valid Apple Distribution identity in halite-signing; run ~/halite/bin/setup-distribution-certificate.sh" >&2
    exit 6
  fi

  : "${HALITE_PROFILE_APP:?testflight.env needs HALITE_PROFILE_APP}" \
    "${HALITE_PROFILE_AUTOFILL:?testflight.env needs HALITE_PROFILE_AUTOFILL}"
  DESTINATION=upload
  [ "$UPLOAD" = export ] && DESTINATION=export
  OPTIONS=build/ExportOptions.plist
  cat > "$OPTIONS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$DESTINATION</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  <key>provisioningProfiles</key>
  <dict>
    <key>sh.halite.vault</key><string>$HALITE_PROFILE_APP</string>
    <key>sh.halite.vault.autofill</key><string>$HALITE_PROFILE_AUTOFILL</string>
  </dict>
  <key>teamID</key><string>$HALITE_TEAM</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
  <key>testFlightInternalTestingOnly</key><true/>
</dict>
</plist>
PLIST
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$OPTIONS" \
    -exportPath build/export "${AUTH[@]}"
  if [ "$UPLOAD" = export ]; then
    # Who signed what, from the exported .ipa (nothing secret: names and profile names).
    X=$(mktemp -d)
    unzip -q build/export/*.ipa -d "$X"
    for b in "$X/Payload/HaliteVault.app" "$X/Payload/HaliteVault.app/PlugIns/HaliteVaultAutoFill.appex"; do
      codesign --verify --strict "$b"
      SIGNER=$(codesign -dvv "$b" 2>&1 | sed -nE 's/^Authority=(Apple Distribution|Apple Development).*/\1/p' | head -1)
      security cms -D -i "$b/embedded.mobileprovision" > "$X/profile.plist"
      PROFILE=$(/usr/libexec/PlistBuddy -c 'Print :Name' "$X/profile.plist")
      echo "testflight: ${b##*/} signed by $SIGNER, profile \"$PROFILE\""
      [ "$SIGNER" = "Apple Distribution" ] || { rm -rf "$X"; echo "testflight: ${b##*/} isn't signed for distribution" >&2; exit 6; }
    done
    rm -rf "$X"
    echo "testflight: exported Halite Vault $WANT to $(pwd)/build/export (not uploaded)"
    exit 0
  fi
  echo "$WANT_VERSION ($WANT_BUILD)" >> "$UPLOADED"
  echo "testflight: uploaded Halite Vault $WANT; it shows in TestFlight once Apple has processed it"
  exit 0
fi

# ---- Where the git checkout is ----
UPLOAD=no
REF=origin/main
while [ $# -gt 0 ]; do
  case "$1" in
    --upload) UPLOAD=yes ;;
    --export) UPLOAD=export ;;
    --ref) REF=$2; shift ;;
    *) echo "usage: HALITE_MAC=<host> $0 [--upload | --export] [--ref <git ref>]" >&2; exit 64 ;;
  esac
  shift
done
: "${HALITE_MAC:?set HALITE_MAC to the SSH host of the Mac}"
cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
git fetch -q origin
SHA=$(git rev-parse --verify "$REF^{commit}")
if [ "$UPLOAD" = yes ] && [ "$SHA" != "$(git rev-parse origin/main)" ]; then
  echo "testflight: uploads come from origin/main only ($REF is $SHA)" >&2
  exit 5
fi
DIR="halite/vault-release/${SHA:0:12}"
echo "testflight: $(git log -1 --format='%h %s' "$SHA") → $HALITE_MAC:$DIR"
# shellcheck disable=SC2029
ssh "$HALITE_MAC" "rm -rf ~/$DIR && mkdir -p ~/$DIR"
git archive "$SHA" VERSION ios | ssh "$HALITE_MAC" "tar -x -C ~/$DIR"
# shellcheck disable=SC2029
ssh "$HALITE_MAC" "bash -l ~/$DIR/ios/scripts/testflight.sh --on-mac $UPLOAD"
