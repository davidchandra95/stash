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
val hostLibrary by tasks.registering(Exec::class) {
    description = "Builds the shared storage for this computer. Cargo knows whether anything changed."
    workingDir = rust
    commandLine("cargo", "build", "--package", "stash-jni")
}
tasks.test {
    dependsOn(hostLibrary)
    inputs.files(fileTree(rust.resolve("target/debug")) { include("libstash_jni.*") })
    systemProperty("java.library.path", rust.resolve("target/debug").path)
    // A copy of a real library, made by `android/test-library-copy.sh`.
    environment("STASH_LIBRARY_COPY", providers.environmentVariable("STASH_LIBRARY_COPY").getOrElse(""))
}
