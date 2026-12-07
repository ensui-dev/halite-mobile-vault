// The release check (README, "Before a release"): drives the app's minified build from a
// separate process, as a person would, with UI Automator. Nothing here is in the app.
plugins {
    id("com.android.test")
}

android {
    namespace = "sh.halite.vault.releasecheck"
    compileSdk = 36

    defaultConfig {
        minSdk = 30
        targetSdk = 36
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    buildTypes {
        // Matches the app's build type of the same name.
        create("minified") {
            signingConfig = signingConfigs.getByName("debug")
            matchingFallbacks += listOf("debug")
        }
    }

    targetProjectPath = ":app"
    // Runs in its own process: the app under test isn't instrumented, so R8 shapes it exactly
    // as it does the release build.
    experimentalProperties["android.experimental.self-instrumenting"] = true
}

androidComponents {
    beforeVariants(selector().all()) { it.enable = it.buildType == "minified" }
}

dependencies {
    implementation("androidx.test.ext:junit:1.2.1")
    implementation("androidx.test:runner:1.6.2")
    implementation("androidx.test.uiautomator:uiautomator:2.3.0")
}
