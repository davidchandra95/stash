/*
 * Phase 2 of the Android plan: throwaway code that compared two text views for the editor.
 * Its checks run on the editor of the app. Remove it once speed and voice were tested on a phone.
 */
plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

android {
    namespace = "local.stash.editortest"
    compileSdk = 37
    defaultConfig {
        applicationId = providers.gradleProperty("testId").getOrElse("local.upnote2.editortest")
        minSdk = 34
        targetSdk = 37
        versionCode = 1
        versionName = "1"
    }
    buildTypes {
        release {
            // Shrinking would need another download, and is not what this test is about.
            isMinifyEnabled = false
            // Only ever installed from this computer.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
    buildFeatures { compose = true }
}

// The recorded edits, so that they can be replayed on a phone.
androidComponents.onVariants { variant ->
    variant.sources.assets?.addStaticSourceDirectory(rootDir.resolve("../fixtures/editor").path)
}

kotlin {
    jvmToolchain(17)
}

dependencies {
    implementation(project(":editor"))
    implementation(libs.compose.foundation)
    implementation(libs.activity.compose)
}
