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

## AI usage

Halite is built with AI assistance, and every change is reviewed by a person before it is merged. See [AI_USAGE.md](AI_USAGE.md).
