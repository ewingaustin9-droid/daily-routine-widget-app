// swift-tools-version: 5.9
import PackageDescription

var targets: [Target] = [
    .testTarget(name: "DailyCoreTests", dependencies: ["DailyCore"]),
]

#if os(Linux)
// Apple platforms ship the SQLite3 module; Linux (used only to run the tests) needs a shim.
targets += [
    .systemLibrary(name: "CSQLite", providers: [.apt(["libsqlite3-dev"])]),
    .target(name: "DailyCore", dependencies: ["CSQLite"]),
]
#else
targets += [.target(name: "DailyCore", linkerSettings: [.linkedLibrary("sqlite3")])]
#endif

let package = Package(
    name: "DailyCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "DailyCore", targets: ["DailyCore"])],
    targets: targets
)
