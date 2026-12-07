pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
        // The core's Gradle plugin sh.halite.licences, published with its AARs.
        maven {
            name = "HaliteCore"
            url = uri("https://maven.pkg.github.com/ensui-dev/halite-core-mobile")
            credentials {
                username = System.getenv("HALITE_PACKAGES_USER") ?: "token"
                password = System.getenv("HALITE_PACKAGES_TOKEN") ?: ""
            }
            content { includeGroupByRegex("sh\\.halite(\\..*)?") }
        }
        mavenLocal { content { includeGroupByRegex("sh\\.halite(\\..*)?") } }
    }
    plugins {
        // The same version as the core's AARs (app/build.gradle.kts; -PcoreVersion to override).
        id("sh.halite.licences") version (providers.gradleProperty("coreVersion").orNull ?: "0.3.5")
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
            url = uri("https://maven.pkg.github.com/ensui-dev/halite-core-mobile")
            credentials {
                username = System.getenv("HALITE_PACKAGES_USER") ?: "token"
                password = System.getenv("HALITE_PACKAGES_TOKEN") ?: ""
            }
            content { includeGroup("sh.halite") }
        }
        // Development against a core built locally (publishReleasePublicationToMavenLocal).
        mavenLocal { content { includeGroup("sh.halite") } }
    }
}
rootProject.name = "halite-vault-mobile"
include(":app")
// Before a release: the minified build on a phone, driven from outside (README).
include(":releasecheck")
