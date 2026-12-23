// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Pilha",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Pilha"),
        // Shared é um link para Pilha/Shared: o mesmo código nos dois, sem precisar de um framework.
        .executableTarget(
            name: "PilhaWidget",
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain", "-Xlinker", "-application_extension"])]
        ),
    ]
)
