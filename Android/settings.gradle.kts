pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "k7rec-android"
include(":text")
include(":store")
include(":sync")
include(":remote")
include(":app")
