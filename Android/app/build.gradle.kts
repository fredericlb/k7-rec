plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
}

android {
    namespace = "rocks.k7.rec.android"
    compileSdk = 36

    defaultConfig {
        applicationId = "rocks.k7.rec.android"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"
    }

    buildTypes {
        release { isMinifyEnabled = false }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    buildFeatures { compose = true }
}

kotlin { jvmToolchain(21) }

// The score page and Verovio are the iOS app's own files, copied into the assets at build time, never twice in the repo.
val scoreAssets = layout.buildDirectory.dir("generated/score-assets")
val copyScoreAssets by tasks.registering(Copy::class) {
    from(rootProject.projectDir.resolve("../App/Resources/Score")) {
        include("score.html", "score.js", "verovio-toolkit-wasm.js", "LICENSE-verovio.txt")
    }
    into(scoreAssets.map { it.dir("score") })
}
android.sourceSets.getByName("main").assets.srcDir(scoreAssets)
tasks.matching { it.name.matches(Regex("merge.*Assets")) }.configureEach { dependsOn(copyScoreAssets) }

dependencies {
    implementation(project(":store"))
    implementation(project(":sync"))
    implementation(project(":text"))
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.foundation)
    implementation(libs.compose.material3)
    implementation(libs.compose.icons)
    implementation(libs.activity.compose)
    implementation(libs.lifecycle.runtime)
    implementation(libs.lifecycle.viewmodel)
    testImplementation(libs.kotlin.test)
    testImplementation(libs.junit)
}
