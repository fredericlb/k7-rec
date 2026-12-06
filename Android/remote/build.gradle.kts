plugins {
    alias(libs.plugins.kotlin.jvm)
}

kotlin {
    jvmToolchain(21)
}

dependencies {
    implementation(project(":store"))
    implementation(project(":sync"))
    testImplementation(libs.kotlin.test)
    testImplementation(libs.junit)
}
