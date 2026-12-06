plugins {
    alias(libs.plugins.kotlin.jvm)
}

kotlin {
    jvmToolchain(21)
}

dependencies {
    implementation(project(":store"))
    testImplementation(libs.kotlin.test)
    testImplementation(libs.junit)
}
