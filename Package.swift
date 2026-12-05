// swift-tools-version: 6.1
import PackageDescription

let tagDirectories = ["", "toolkit", "mpeg", "mpeg/id3v1", "mpeg/id3v2",
                      "mpeg/id3v2/frames", "mp4", "ape", "mpc", "wavpack",
                      "ogg", "ogg/flac", "ogg/opus", "ogg/speex", "ogg/vorbis",
                      "flac", "utfcpp"]
let package = Package(
    name: "LocalPress",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "LocalPress", targets: ["LocalPress"])],
    targets: [
        .target(name: "TagBridge", publicHeadersPath: "include",
                cxxSettings: tagDirectories.map { .headerSearchPath("vendor/" + $0) }
                    + [.define("TAGLIB_STATIC")], linkerSettings: [.linkedLibrary("z")]),
        .target(name: "LocalPressCore", dependencies: ["TagBridge"]),
        .executableTarget(name: "LocalPress", dependencies: ["LocalPressCore"]),
        .testTarget(name: "LocalPressTests", dependencies: ["LocalPressCore", "LocalPress"],
                    resources: [.copy("Fixtures")])
    ],
    swiftLanguageModes: [.v5],
    cxxLanguageStandard: .cxx17
)
