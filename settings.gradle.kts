pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
        // The core's Gradle plugin dev.ensui.halite.licences, published with its AARs.
        maven {
            name = "HaliteCore"
            url = uri("https://maven.pkg.github.com/ensui-dev/halite-mobile-core")
            credentials {
                username = System.getenv("HALITE_PACKAGES_USER") ?: "token"
                password = System.getenv("HALITE_PACKAGES_TOKEN") ?: ""
            }
            content { includeGroupByRegex("dev\\.ensui\\.halite.*") }
        }
        mavenLocal { content { includeGroupByRegex("dev\\.ensui\\.halite.*") } }
    }
    plugins {
        // The same version as the core's AARs (app/build.gradle.kts; -PcoreVersion to override).
        id("dev.ensui.halite.licences") version (providers.gradleProperty("coreVersion").orNull ?: "0.2.0")
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
        // The Halite mobile core (decision D58): GitHub Packages, with a read-only token.
        maven {
            name = "HaliteCore"
            url = uri("https://maven.pkg.github.com/ensui-dev/halite-mobile-core")
            credentials {
                username = System.getenv("HALITE_PACKAGES_USER") ?: "token"
                password = System.getenv("HALITE_PACKAGES_TOKEN") ?: ""
            }
            content { includeGroup("dev.ensui.halite") }
        }
        // Development against a core built locally (publishReleasePublicationToMavenLocal).
        mavenLocal { content { includeGroup("dev.ensui.halite") } }
    }
}
rootProject.name = "halite-vault"
include(":app")
