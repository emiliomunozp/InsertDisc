// swift-tools-version:5.9
import Foundation
import PackageDescription

var productos: [Product] = [.executable(name: "Pruebas", targets: ["Pruebas"])]
var partes: [Target] = [.executableTarget(name: "Pruebas", dependencies: ["DirectorCore"])]
var sistema: [Target.Dependency] = []
#if os(Windows)
sistema = ["CWin32"]
// Icono y manifiesto: se generan antes con  rc /fo windows\\app.res windows\\app.rc
let recursos = Context.packageDirectory + "/windows/app.res"
var enlace = ["-Xlinker", "/SUBSYSTEM:WINDOWS", "-Xlinker", "/ENTRY:mainCRTStartup"]
if FileManager.default.fileExists(atPath: recursos) { enlace += ["-Xlinker", recursos] }
productos.append(.executable(name: "InsertDisc", targets: ["WindowsApp"]))
partes += [
    .target(name: "CWin32", linkerSettings: ["user32", "gdi32", "winmm", "comdlg32", "shell32"].map { .linkedLibrary($0) }),
    .executableTarget(name: "WindowsApp", dependencies: ["DirectorCore", "CWin32"], linkerSettings: [.unsafeFlags(enlace)]),
]
#else
productos.append(.executable(name: "InsertDisc", targets: ["MacApp"]))
partes.append(.executableTarget(name: "MacApp", dependencies: ["DirectorCore"]))
#endif

let package = Package(
    name: "InsertDisc",
    platforms: [.macOS(.v13)],
    products: productos,
    targets: [.target(name: "DirectorCore", dependencies: sistema, swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .release))])] + partes)
