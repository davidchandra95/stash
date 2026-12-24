plugins {
    alias(libs.plugins.android.library)
}

android {
    namespace = "local.stash.editor"
    compileSdk = 37
    defaultConfig { minSdk = 34 }
}

kotlin {
    jvmToolchain(17)
}

dependencies {
    api(project(":document"))
    testImplementation(libs.junit)
}
