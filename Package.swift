// swift-tools-version:5.9
import Foundation
import PackageDescription

var productList: [Product] = [.executable(name: "TestRunner", targets: ["TestRunner"])]
var targetList: [Target] = [.executableTarget(name: "TestRunner", dependencies: ["DirectorCore"])]
var systemDependencies: [Target.Dependency] = []
#if os(Windows)
systemDependencies = ["CWin32"]
// Icon and manifest, built beforehand: cd windows && rc /fo app.res app.rc
let resources = Context.packageDirectory + "/windows/app.res"
var linkFlags = ["-Xlinker", "/SUBSYSTEM:WINDOWS", "-Xlinker", "/ENTRY:mainCRTStartup"]
if FileManager.default.fileExists(atPath: resources) { linkFlags += ["-Xlinker", resources] }
productList.append(.executable(name: "InsertDisc", targets: ["WindowsApp"]))
targetList += [
    .target(name: "CWin32", linkerSettings: ["user32", "gdi32", "winmm", "comdlg32", "shell32"].map { .linkedLibrary($0) }),
    .executableTarget(name: "WindowsApp", dependencies: ["DirectorCore", "CWin32"], linkerSettings: [.unsafeFlags(linkFlags)]),
]
#else
productList.append(.executable(name: "InsertDisc", targets: ["MacApp"]))
targetList.append(.executableTarget(name: "MacApp", dependencies: ["DirectorCore"]))
#endif

let package = Package(
    name: "InsertDisc",
    platforms: [.macOS(.v12)],
    products: productList,
    targets: [.target(name: "DirectorCore", dependencies: systemDependencies, swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .release))])] + targetList)
