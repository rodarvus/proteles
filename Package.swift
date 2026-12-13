// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Proteles",
    platforms: [
        .macOS(.v15),
        // iOS floor is 26 (D-125): no iOS UI exists yet, so the floor costs
        // nothing and buys the iOS 26 text/selection/observation APIs. Spelled
        // as a string because `.v26` needs swift-tools-version 6.2, and this
        // manifest stays at 6.0 so Xcode 16 can still build the macOS package.
        .iOS("26.0")
    ],
    products: [
        .library(name: "MudCore", targets: ["MudCore"]),
        .library(name: "MudUI", targets: ["MudUI"]),
        .library(name: "MudAppCore", targets: ["MudAppCore"]),
        .library(name: "MudOutputCore", targets: ["MudOutputCore"]),
        .library(name: "MudOutputView_macOS", targets: ["MudOutputView_macOS"]),
        .library(name: "MudOutputView_iOS", targets: ["MudOutputView_iOS"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-log.git", from: "1.5.0"),
        .package(url: "https://github.com/apple/swift-collections.git", from: "1.1.0"),
        .package(url: "https://github.com/apple/swift-algorithms.git", from: "1.2.0"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        // Sparkle is consumed only by the XcodeGen app target (D-100), not by any
        // SwiftPM library/test target here. But because the app references this
        // package by path, the *root* Package.resolved is the lock file both
        // `swift build` and `xcodebuild` write to — and SwiftPM (no Sparkle) vs
        // Xcode (with Sparkle) wrote different pin sets + originHashes, so the
        // file flip-flopped on every alternation between the gates and an app
        // build. Declaring Sparkle here too makes both resolvers emit a
        // byte-identical Package.resolved (verified), ending the churn. No target
        // links it, so `swift build` prints a benign "dependency 'sparkle' is not
        // used by any target" warning — the accepted cost (D-112).
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0")
    ],
    targets: [
        .systemLibrary(name: "CZlib"),
        .target(
            name: "CLua",
            exclude: ["LICENSE.txt", "PROVENANCE.md"],
            cSettings: [
                // macOS: the full macOS/POSIX feature set (dlopen-based package
                // loading, etc.). The Lua environment is sandboxed at runtime
                // (D-10), not at compile time.
                .define("LUA_USE_MACOSX", .when(platforms: [.macOS])),
                // iOS: plain POSIX, deliberately WITHOUT LUA_USE_MACOSX. That
                // macro also selects Lua 5.1's legacy dyld loader
                // (LUA_DL_DYLD -> NSLinkModule, NSCreateObjectFileImageFromFile,
                // _dyld_present, …), every symbol of which is unavailable on
                // iOS — 8 hard compile errors in loadlib.c. Plain POSIX leaves
                // LUA_DL_* undefined, so loadlib.c compiles its "dynamic
                // libraries not enabled" stub instead. That is the posture we
                // want regardless of the compile error: loading native code at
                // runtime is barred by the iOS sandbox and by App Store
                // guideline 2.5.2, and D-10 already denies it in Lua.
                .define("LUA_USE_POSIX", .when(platforms: [.iOS])),
                // iOS: make os.execute inert instead of calling system(), which
                // iOS marks __unavailable. See the PROTELES PATCH note in
                // Sources/CLua/loslib.c and Sources/CLua/PROVENANCE.md.
                .define("LUA_NO_SYSTEM", .when(platforms: [.iOS]))
            ]
        ),
        // The vendored `lsqlite3` Lua↔SQLite binding (Tiago Dionizio / Doug
        // Currie, MIT). Lets MUSHclient-compat plugins read the mapper DB and
        // keep their own SQLite stores; sandboxed to a per-profile dir at
        // runtime. Links the system SQLite (same one GRDB uses).
        .target(
            name: "CLSQLite3",
            dependencies: ["CLua"],
            exclude: ["LICENSE.txt"],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .target(
            name: "MudCore",
            dependencies: [
                "CZlib",
                "CLua",
                "CLSQLite3",
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Collections", package: "swift-collections"),
                .product(name: "Algorithms", package: "swift-algorithms"),
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            resources: [
                // Nick Gammon's MUSHclient helper libs (wait/check) — bundled
                // for the compat shim + dinv; see Resources/MUSHHelpers/PROVENANCE.md.
                // (Search-and-Destroy's own Lua is NOT bundled — it's a separate,
                // user-installed download; see SearchAndDestroyInstaller.)
                .copy("Resources/MUSHHelpers"),
                // Vendored dinv inventory manager (MIT; run verbatim through
                // the MUSHclient compat shim — see Resources/dinv/PROVENANCE.md).
                .copy("Resources/dinv"),
                // Vendored leveldb leveling database (MIT; run verbatim through
                // the compat shim — see Resources/leveldb/PROVENANCE.md).
                .copy("Resources/leveldb"),
                // Aardwolf's command list (from `help commands`) — the base
                // first-word completion vocabulary (#31).
                .copy("Resources/aardwolf-commands.txt"),
                // Aardwolf's skill/spell list (from `allspells all`) — the
                // `cast <spell>` argument source (#32).
                .copy("Resources/aardwolf-spells.txt")
            ]
        ),
        .target(
            name: "MudUI",
            dependencies: ["MudCore"]
        ),
        // The platform-neutral half of the output view (#108): encoders, the
        // attributed-string builder, the rendered document (eviction), the
        // coalescing feed and the anchor math. Shared by the macOS view and
        // the iOS view to come; tested on both (the MudCore-iOS scheme).
        // The session glue both app targets wire around a SessionController
        // (I0b, D-131/D-134): session construction and resume, the
        // notification/cue/speech services, the completion caches, and the
        // stream + preference wiring. Platform-neutral; builds for iOS.
        .target(
            name: "MudAppCore",
            dependencies: ["MudCore", "MudUI", "MudOutputCore"]
        ),
        .target(
            name: "MudOutputCore",
            dependencies: [
                "MudCore",
                .product(name: "Collections", package: "swift-collections")
            ]
        ),
        .target(
            name: "MudOutputView_macOS",
            dependencies: ["MudCore", "MudOutputCore"]
        ),
        // The UIKit output view (I1, #95) over MudOutputCore. SwiftPM can't
        // exclude a target per platform, so every source sits inside
        // `#if os(iOS)` and the target compiles to nothing on macOS; it builds
        // and tests in the MudCore-iOS scheme.
        .target(
            name: "MudOutputView_iOS",
            dependencies: ["MudCore", "MudOutputCore"]
        ),
        .testTarget(
            name: "MudCoreTests",
            dependencies: [
                "MudCore",
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            resources: [
                .copy("Fixtures")
            ]
        ),
        .testTarget(
            name: "MudUITests",
            dependencies: ["MudUI"]
        ),
        .testTarget(
            name: "MudAppCoreTests",
            dependencies: ["MudAppCore"]
        ),
        .testTarget(
            name: "MudOutputCoreTests",
            dependencies: ["MudOutputCore"]
        ),
        .testTarget(
            name: "MudOutputView_macOSTests",
            dependencies: ["MudOutputView_macOS", "MudOutputCore"]
        ),
        .testTarget(
            name: "MudOutputView_iOSTests",
            dependencies: ["MudOutputView_iOS", "MudOutputCore"]
        )
    ],
    swiftLanguageModes: [.v6]
)
