// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Notepad",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NotepadCore"),
        .executableTarget(
            name: "Notepad", dependencies: ["NotepadCore"],
            // SwiftPM SDK sürümünü 14.0 yazar ve macOS eski görünüme geçer; pencere düğmeleri güncel boyutta olsun.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "macos", "-Xlinker", "14.0", "-Xlinker", "26.5"])]
        ),
        .testTarget(name: "NotepadCoreTests", dependencies: ["NotepadCore"]),
        .testTarget(name: "NotepadAppTests", dependencies: ["Notepad", "NotepadCore"]),
    ],
    swiftLanguageModes: [.v5]
)
