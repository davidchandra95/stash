plugins {
    alias(libs.plugins.kotlin.jvm)
}

kotlin {
    jvmToolchain(17)
}

dependencies {
    api(project(":model"))
    api(libs.coroutines.core)
    testImplementation(libs.junit)
}

// The tests use the real storage, built for this computer.
val rust = rootDir.resolve("../src-tauri")
// Set by `android/test-sync.sh`, whose build trusts only its own server and is kept apart.
val syncTest = providers.environmentVariable("STASH_SYNC_TEST_URL").isPresent
val target = rust.resolve(if (syncTest) "target/sync-test" else "target")
val hostLibrary by tasks.registering(Exec::class) {
    description = "Builds the shared storage for this computer. Cargo knows whether anything changed."
    workingDir = rust
    commandLine(listOf("cargo", "build", "--package", "stash-jni", "--target-dir", target.path) + if (syncTest) listOf("--features", "sync-test") else emptyList())
}
tasks.test {
    dependsOn(hostLibrary)
    // Each run has a new server.
    if (syncTest) outputs.upToDateWhen { false }
    if (syncTest) outputs.doNotCacheIf("needs a server") { true }
    inputs.files(fileTree(target.resolve("debug")) { include("libstash_jni.*") })
    systemProperty("java.library.path", target.resolve("debug").path)
    // A copy of a real library, made by `android/test-library-copy.sh`.
    environment("STASH_LIBRARY_COPY", providers.environmentVariable("STASH_LIBRARY_COPY").getOrElse(""))
}
