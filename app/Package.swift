// swift-tools-version:5.10
import PackageDescription

// Run ../scripts/build-ffi.sh first: it produces Generated/ (static lib, C header, Swift bindings).
let generated = Context.packageDirectory + "/Generated"

let package = Package(
    name: "DemoAnimator",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "demo-animator-cli", targets: ["demo-animator-cli"]),
        .executable(name: "DemoAnimatorApp", targets: ["DemoAnimatorApp"]),
    ],
    targets: [
        .systemLibrary(name: "animator_ffiFFI", path: "Generated/include"),
        .target(
            name: "AnimatorBindings",
            dependencies: ["animator_ffiFFI"],
            path: "Generated/swift",
            linkerSettings: [
                .unsafeFlags(["-L", generated + "/lib"]),
                .linkedLibrary("animator_ffi"),
                .linkedFramework("Metal"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("IOSurface"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Foundation"),
            ]
        ),
        .target(name: "AnimatorKit", dependencies: ["AnimatorBindings"]),
        .executableTarget(name: "demo-animator-cli", dependencies: ["AnimatorKit"]),
        .executableTarget(name: "DemoAnimatorApp", dependencies: ["AnimatorKit"]),
        // `swift test`. The CLI is a dependency so its end-to-end checks always run the build under test.
        .testTarget(name: "AnimatorKitTests", dependencies: ["AnimatorKit", "demo-animator-cli"]),
    ]
)
