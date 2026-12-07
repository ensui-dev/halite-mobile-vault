// Halite Vault for Android: two-factor codes, encrypted on the phone, on the shared
// Rust core (halite-core-android). Jetpack Compose UI; the Keystore and the biometric
// prompt here, everything else in the core.
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    // The open-source notices for the Java and Kotlin libraries this app ships (the core's own
    // tool): assets/halite/licences-android.json, shown in Settings → About → Licences.
    id("dev.ensui.halite.licences")
}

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
        versionCode = 1
        versionName = "0.1.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }
    packaging { resources.excludes += "/META-INF/{AL2.0,LGPL2.1}" }
}

dependencies {
    val core = providers.gradleProperty("coreVersion").orNull ?: "0.2.0"
    implementation("dev.ensui.halite:halite-core-android:$core")
    // The suite's Compose theme, generated from the design tokens (published with the core).
    implementation("dev.ensui.halite:halite-ui-android:$core")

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
