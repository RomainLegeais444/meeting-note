// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotesReunion",
    defaultLocalization: "fr",
    platforms: [.macOS("26.0")],
    targets: [
        // Logique pure, testée par `swift test`.
        .target(name: "NotesCore"),
        // L'appli (barre des menus, captures, raccourcis). Mode Swift 5 : les rappels Core Audio
        // tournent sur des fils temps réel que le contrôle strict de Swift 6 ne sait pas décrire.
        .executableTarget(
            name: "NotesReunion",
            dependencies: ["NotesCore"],
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.linkedFramework("Carbon"), .linkedFramework("CoreAudio")]
        ),
        .testTarget(name: "NotesCoreTests", dependencies: ["NotesCore"]),
    ]
)
