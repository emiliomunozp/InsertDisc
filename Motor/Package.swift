// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "Motor",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "JuegoApp", targets: ["JuegoApp"]), .executable(name: "Pruebas", targets: ["Pruebas"])],
    targets: [
        .target(name: "DirectorCore", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .release))]),
        .executableTarget(name: "JuegoApp", dependencies: ["DirectorCore"]),
        .executableTarget(name: "Pruebas", dependencies: ["DirectorCore"]),
    ])
