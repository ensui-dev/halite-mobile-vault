// Halite Vault for Android: two-factor codes, encrypted on the phone, on the shared
// Rust core (halite-core-android). Jetpack Compose UI; the Keystore and the biometric
// prompt here, everything else in the core.
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    // The open-source notices for the Java and Kotlin libraries this app ships (the core's own
    // tool): assets/halite/licences-android.json, shown in Settings → About → Licences.
    id("sh.halite.licences")
}

// The one version for Android and iOS: VERSION at the repo's root (xcconfig syntax, so Xcode
// includes it as it is). Raised when Vault is tagged for a release; the build rises every release.
val release: Map<String, String> = rootProject.file("VERSION").readLines()
    .mapNotNull { Regex("""^\s*([A-Z_]+)\s*=\s*(\S+)\s*$""").find(it)?.destructured?.let { (k, v) -> k to v } }
    .toMap()
val appVersion = release["MARKETING_VERSION"]?.takeIf { Regex("""\d+\.\d+\.\d+""").matches(it) }
    ?: error("VERSION: MARKETING_VERSION must be X.Y.Z")
val appBuild = release["CURRENT_PROJECT_VERSION"]?.toIntOrNull()?.takeIf { it > 0 }
    ?: error("VERSION: CURRENT_PROJECT_VERSION must be a whole number above 0")
val core = providers.gradleProperty("coreVersion").orNull ?: "0.3.5"

android {
    namespace = "sh.halite.vault"
    compileSdk = 36

    defaultConfig {
        // The store ID (owner, 2026-12-07): reverse-DNS of halite.sh, the same on iOS.
        // Permanent once uploaded to Google Play.
        applicationId = "sh.halite.vault"
        // Android 11+: per-use authentication by biometrics or the device PIN (D29, D32).
        minSdk = 30
        targetSdk = 36
        versionCode = appBuild
        versionName = appVersion
        // Shown in Settings → About under the app's version.
        buildConfigField("String", "CORE_VERSION", "\"$core\"")
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
        // The release build's R8 pass and rules, signed with the debug key so it installs next
        // to nothing secret: what :releasecheck drives before a release (README). Keep rules
        // only fail at runtime; the release build once crashed at launch.
        create("minified") {
            initWith(getByName("debug"))
            // Its own app ID, next to any installed Vault: the check clears its data and
            // uninstalls it, which must never touch a real vault.
            applicationIdSuffix = ".minified"
            isDebuggable = false
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            matchingFallbacks += listOf("release")
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }
    packaging { resources.excludes += "/META-INF/{AL2.0,LGPL2.1}" }
}

dependencies {
    implementation("sh.halite:halite-core-android:$core")
    // The suite's Compose theme, generated from the design tokens (published with the core).
    implementation("sh.halite:halite-ui-android:$core")

    implementation(platform("androidx.compose:compose-bom:2025.06.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.9.1")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.9.1")
    implementation("androidx.lifecycle:lifecycle-process:2.9.1")
    implementation("androidx.biometric:biometric:1.1.0")
    implementation("androidx.fragment:fragment-ktx:1.8.8")
    implementation("androidx.camera:camera-camera2:1.4.2")
    implementation("androidx.camera:camera-lifecycle:1.4.2")
    implementation("androidx.camera:camera-view:1.4.2")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    // The monthly backup reminder's daily check (DM9).
    implementation("androidx.work:work-runtime-ktx:2.10.1")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.10.2")
    androidTestImplementation(platform("androidx.compose:compose-bom:2025.06.00"))
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    androidTestImplementation("androidx.compose.ui:ui-test-junit4-accessibility")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}
