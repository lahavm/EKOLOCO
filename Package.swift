// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "EKOLOCO",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "EKOLOCO", targets: ["EKOLOCO"])
    ],
    targets: [
        .systemLibrary(
            name: "EkoFFI",
            path: "eko-ffi/include"
        ),
        .executableTarget(
            name: "EKOLOCO",
            dependencies: ["EkoFFI"],
            path: "Sources/EKOLOCO",
            linkerSettings: [
                .unsafeFlags([
                    "-Leko-ffi/lib",
                    "-leko_ffi"
                ]),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("MediaPlayer"),
                .linkedFramework("AppKit"),
                .linkedLibrary("c++"),
                .linkedLibrary("iconv"),
                .linkedLibrary("z")
            ]
        )
    ]
)
