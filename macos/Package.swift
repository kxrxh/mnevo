// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Mnevo",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "Mnevo", targets: ["Mnevo"])],
    targets: [
        .systemLibrary(name: "MnevoCore"),
        .executableTarget(
            name: "Mnevo",
            dependencies: ["MnevoCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("Security"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(name: "MnevoTests", dependencies: ["Mnevo"]),
    ]
)
