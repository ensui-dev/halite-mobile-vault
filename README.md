# Halite Authenticator

Two-factor codes in an encrypted vault on your phone, part of the Halite suite. Works on
its own, offline: no account, no server, no internet permission.

**Status: N1 (Android, M1 parity), in progress.** Native: Jetpack Compose on Android
(this repository), SwiftUI on iOS later. The vault, codes, backups and QR decoding come
from the shared Rust core (`dev.ensui.halite:halite-core-android`, from halite-mobile-core).

```sh
./gradlew :app:testDebugUnitTest   # the app's logic, with fakes
./gradlew :app:assembleDebug        # a debug APK
```

The core comes from GitHub Packages (`HALITE_PACKAGES_USER` / `HALITE_PACKAGES_TOKEN`, a
read-only token), or from `~/.m2` when built locally
(`publishReleasePublicationToMavenLocal -PcoreVersion=0.1.0-dev` in halite-mobile-core).
Needs the Android SDK (`ANDROID_HOME`) and a JDK.
