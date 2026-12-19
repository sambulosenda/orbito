// swift-tools-version:5.10
import PackageDescription

// Run ../scripts/build-ffi.sh first: it produces Generated/ (static lib, C header, Swift bindings).
let generated = Context.packageDirectory + "/Generated"
// The App Store's copy carries no updater: the store updates it, and an app from the store may
// not update itself. scripts/appstore.sh builds it with ORBITO_APP_STORE=1, which leaves Sparkle
// out of the build altogether (the app's code checks with `canImport(Sparkle)`).
let appStore = Context.environment["ORBITO_APP_STORE"] == "1"

let package = Package(
    name: "DemoAnimator",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "demo-animator-cli", targets: ["demo-animator-cli"]),
        .executable(name: "bezelcut-mcp", targets: ["bezelcut-mcp"]),
        .executable(name: "DemoAnimatorApp", targets: ["DemoAnimatorApp"]),
    ],
    dependencies: appStore ? [] : [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")],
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
                .linkedFramework("CoreText"),
                .linkedFramework("Foundation"),
            ]
        ),
        .target(name: "AnimatorKit", dependencies: ["AnimatorBindings"]),
        .executableTarget(name: "demo-animator-cli", dependencies: ["AnimatorKit"]),
        // The agent server. Its folder keeps the name from before the app was renamed (Orbito to Bezelcut).
        .executableTarget(name: "bezelcut-mcp", dependencies: ["AnimatorKit"], path: "Sources/orbito-mcp"),
        .executableTarget(name: "DemoAnimatorApp",
                          dependencies: ["AnimatorKit"] + (appStore ? [] : [.product(name: "Sparkle", package: "Sparkle")]),
                          swiftSettings: appStore ? [.define("APP_STORE")] : []),
        // `swift test`. The CLI and MCP server are dependencies so end-to-end checks always run the build under test.
        .testTarget(name: "AnimatorKitTests", dependencies: ["AnimatorKit", "demo-animator-cli", "bezelcut-mcp"]),
        .testTarget(name: "DemoAnimatorAppTests", dependencies: ["DemoAnimatorApp", "AnimatorKit"]),
    ]
)
