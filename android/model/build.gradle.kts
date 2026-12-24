plugins {
    alias(libs.plugins.kotlin.jvm)
}

kotlin {
    jvmToolchain(17)
}

dependencies {
    api(project(":document"))
    testImplementation(libs.junit)
}

// The test cases shared with the Mac app and the TypeScript editor.
val fixtures = rootDir.resolve("../fixtures")
tasks.test {
    inputs.dir(fixtures)
    systemProperty("stash.fixtures", fixtures.path)
    // Made-up notes and tasks, which the Mac app shows without a library.
    val sample = rootDir.resolve("../macos/Sources/StashModel/Resources/sample-library.json")
    inputs.file(sample)
    systemProperty("stash.sample", sample.path)
}
