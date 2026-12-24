plugins {
    alias(libs.plugins.kotlin.jvm)
}

kotlin {
    jvmToolchain(17)
}

dependencies {
    api(libs.serialization.json)
    implementation(libs.jsoup)
    runtimeOnly(libs.re2j)
    testImplementation(libs.junit)
}

// The test cases shared with the Mac app and the TypeScript editor.
val fixtures = rootDir.resolve("../fixtures")
tasks.test {
    inputs.dir(fixtures)
    systemProperty("stash.fixtures", fixtures.path)
}

// The note format has one copy, generated from the TipTap editor.
tasks.processResources {
    from(fixtures.resolve("editor/schema.json")) { into("stash") }
    from(rootDir.resolve("../macos/Sources/StashDocument/Resources/domains.txt")) { into("stash") }
}
