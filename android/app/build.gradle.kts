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
        testInstrumentationRunner = "local.stash.app.DeviceChecks"
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
    implementation(project(":storage"))
    implementation(libs.compose.foundation)
    implementation(libs.activity.compose)
    implementation(libs.coroutines.android)
    implementation(rust.certificates)
    testImplementation(libs.junit)
}

/** Builds the shared Rust storage for phones and emulators. Always optimized, since SQLite is slow without it. */
abstract class BuildStorage : DefaultTask() {
    @get:InputFiles @get:PathSensitive(PathSensitivity.RELATIVE) abstract val sources: ConfigurableFileCollection
    @get:Internal abstract val workspace: DirectoryProperty
    @get:OutputDirectory abstract val libraries: DirectoryProperty
    @get:Inject abstract val processes: ExecOperations

    @TaskAction fun build() {
        processes.exec {
            workingDir = workspace.get().asFile
            environment("CARGO_PROFILE_RELEASE_STRIP", "symbols")
            commandLine(
                "cargo", "ndk", "--target", "arm64-v8a", "--target", "x86_64", "--platform", "34",
                "--output-dir", libraries.get().asFile.path, "build", "--release", "--locked", "--package", "stash-jni",
            )
        }
    }
}
val buildStorage by tasks.registering(BuildStorage::class) {
    val repository = rootDir.resolve("..")
    workspace = repository.resolve("src-tauri")
    sources.from(fileTree(repository.resolve("crates")), repository.resolve("src-tauri/Cargo.toml"), repository.resolve("src-tauri/Cargo.lock"))
}
androidComponents.onVariants { variant ->
    variant.sources.jniLibs?.addGeneratedSourceDirectory(buildStorage, BuildStorage::libraries)
}
