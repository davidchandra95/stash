plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

android {
    namespace = "local.stash.app"
    compileSdk = 37
    defaultConfig {
        // Its own ID and data, beside the current app, until cutover.
        applicationId = "local.upnote2.native"
        minSdk = 34
        targetSdk = 37
        versionCode = 1
        versionName = "2.0-preview"
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
    }
    buildFeatures { compose = true }
}

kotlin {
    jvmToolchain(17)
}

dependencies {
    implementation(project(":editor"))
    implementation(project(":model"))
    implementation(libs.compose.foundation)
    implementation(libs.activity.compose)
}
