// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "StashNative",
  platforms: [.macOS("27.0")],
  targets: [
    .target(name: "StashDocument", resources: [.process("Resources")]),
    .target(name: "StashEditor", dependencies: ["StashDocument"]),
    .target(name: "StashModel", dependencies: ["StashDocument"], resources: [.process("Resources")]),
    // The Rust storage shared with the current app. Built by build-core.sh.
    .binaryTarget(name: "StashCore", path: "build/StashCore.xcframework"),
    .target(name: "StashStorage", dependencies: ["StashCore", "StashDocument", "StashModel"]),
    .executableTarget(
      name: "Stash", dependencies: ["StashDocument", "StashEditor", "StashModel", "StashStorage"], resources: [.process("Resources")]),
    .testTarget(name: "StashEditorTests", dependencies: ["Stash", "StashEditor"]),
    .testTarget(name: "StashDocumentTests", dependencies: ["StashDocument"]),
    .testTarget(name: "StashModelTests", dependencies: ["StashModel"]),
    .testTarget(name: "StashStorageTests", dependencies: ["StashStorage"]),
  ],
  swiftLanguageModes: [.v5]
)
