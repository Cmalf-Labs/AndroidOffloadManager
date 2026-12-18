// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AndroidOffloadManager",
    platforms: [.macOS("14.0")],
    targets: [
        .systemLibrary(
            name: "CLibMTP",
            path: "Sources/CLibMTP"
        ),
        .executableTarget(
            name: "AndroidOffloadManager",
            dependencies: ["CLibMTP"],
            path: "Sources/AndroidOffloadManager",
            resources: [.copy("Resources/qr_paypal.png"),
                        .copy("Resources/qr_binance.png"),
                        .copy("Resources/app-icon.png")],
            cSettings: [
                .unsafeFlags(["-I/usr/local/opt/libmtp/include",
                              "-I/usr/local/opt/libusb/include"]),
            ],
            linkerSettings: [
                .unsafeFlags(["-L/usr/local/opt/libmtp/lib"]),
                .linkedLibrary("mtp"),
            ]
        ),
    ]
)
