pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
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
