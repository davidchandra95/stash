pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
// Android's certificate check for the shared Rust code comes with its Cargo package, in the version of Cargo.lock.
val rustPackages = providers.exec {
    commandLine(
        "cargo", "metadata", "--format-version", "1", "--locked", "--filter-platform", "aarch64-linux-android",
        "--manifest-path", rootDir.resolve("../src-tauri/Cargo.toml").path,
    )
}.standardOutput.asText.get()
val certificateCheck = (groovy.json.JsonSlurper().parseText(rustPackages) as Map<*, *>)["packages"]
    .let { it as List<*> }.map { it as Map<*, *> }.first { it["name"] == "rustls-platform-verifier-android" }

dependencyResolutionManagement {
    repositoriesMode = RepositoriesMode.FAIL_ON_PROJECT_REPOS
    repositories {
        google()
        mavenCentral()
        exclusiveContent {
            forRepository { maven(File(certificateCheck["manifest_path"] as String).resolveSibling("maven")) }
            filter { includeGroup("rustls") }
        }
    }
    versionCatalogs {
        create("rust") {
            library("certificates", "rustls", "rustls-platform-verifier").version(certificateCheck["version"] as String)
        }
    }
}

rootProject.name = "stash-android"
include(":document", ":model", ":storage", ":editor", ":app", ":editor-test")
