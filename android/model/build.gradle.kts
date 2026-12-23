plugins {
    alias(libs.plugins.kotlin.jvm)
}

kotlin {
    jvmToolchain(17)
}

dependencies {
    testImplementation(libs.junit)
}

// The test cases shared with the Mac app and the TypeScript editor.
val fixtures = rootDir.resolve("../fixtures")
tasks.test {
    inputs.dir(fixtures)
    systemProperty("stash.fixtures", fixtures.path)
}
