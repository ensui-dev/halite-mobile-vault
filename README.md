# Halite Vault

Two-factor codes, encrypted on your phone, part of the Halite suite. Works on
its own, offline: no account, no server, no internet permission.

**Status: N1 (Android, M1 parity), in progress.** Native: Jetpack Compose on Android
(this repository), SwiftUI on iOS later. The vault, codes, backups and QR decoding come
from the shared Rust core (`sh.halite:halite-core-android`, from halite-core-mobile).

```sh
./gradlew :app:testDebugUnitTest   # the app's logic, with fakes
./gradlew :app:lintDebug            # Android lint
./gradlew :app:assembleRelease      # the minified release APK (R8): what ships
./gradlew :app:connectedDebugAndroidTest   # the UI tests, on a connected phone
```

CI (`.github/workflows/ci.yml`) runs the unit tests, lint, and the debug and release builds
on every pull request.

The core (its AARs and the Gradle plugin `sh.halite.licences`) comes from GitHub
Packages (`HALITE_PACKAGES_USER` / `HALITE_PACKAGES_TOKEN`, a read-only token), or from `~/.m2`
when built locally: in halite-core-mobile, `scripts/build-android.sh --release`, then
`publishReleasePublicationToMavenLocal` for the two AARs and `:halite-licences-gradle:publishToMavenLocal`,
and build this app with `-PcoreVersion=0.0.0-dev`.
Needs the Android SDK (`ANDROID_HOME`) and a JDK.

## Before a release

The release build is minified by R8, and wrong keep rules only show when the app runs; the UI
tests above run the unminified debug build. So before tagging a release, run the release check
on a phone:

```sh
scripts/release-check.sh
```

- It builds the app with the release build's R8 pass and rules (the `minified` build type,
  signed with the debug key) and drives it from outside with UI Automator (`releasecheck/`):
  setup, an account by setup key, the first backup through the file picker, an account by
  setup link and its code (checked against an independent TOTP), lock and unlock.
- The phone: Android 11 or later, USB debugging on, a screen lock set, unlocked and awake.
- Setup and unlock need the screen lock: when the phone asks to confirm it's you (twice), enter
  its PIN on the phone. The PIN is never passed in.
- The build it checks has its own app ID, `sh.halite.vault.minified`, so it installs next to
  any Halite Vault on the phone and never touches it. It clears that copy's data before and
  after, deletes the backup file it saved, and uninstalls itself and the copy at the end. If
  `sh.halite.vault.minified` is already installed, the script stops rather than wipe it.
- A failure that says the app isn't running is usually R8: see `adb logcat -b crash`, and fix
  the keep rules in `app/proguard-rules.pro`.

## AI usage

Halite is built with AI assistance, and every change is reviewed by a person before it is merged. See [AI_USAGE.md](AI_USAGE.md).
