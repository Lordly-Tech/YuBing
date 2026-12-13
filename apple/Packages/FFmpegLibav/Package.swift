// swift-tools-version: 6.2

import PackageDescription

// The binaries below come from the same pinned release as YuBing's original
// FFmpeg package. libavdevice is omitted because YuBing only reads local files.
let release = "min.v7.1.3.0"
let frameworkChecksums = [
    "libavcodec": "03426fcda41ec61b925afbb6cf0c5e8796c569443ef53f32bbb74191f0b4386c",
    "libavfilter": "c4fa55e438cc1638357f48c07716e2712b0f78b7e83f7824ff3b07fc4d4ed9c7",
    "libavformat": "e5e4e7ef94a275529c0852f2865e0dc6f3965c1ee991e281ecaa525529ab8e2c",
    "libavutil": "b87310b863224f7bf7095c1aae8835d173335bd945714776d9e9d6e2fa6eded7",
    "libswresample": "46bbe79946676a0293ae8f60ef27980a2bee93abf1b8fa3b43466ddc985e5df4",
    "libswscale": "1497cee3d8fd96fef8dc1480b20aacaa5717c875fb9c80ec698a34552372e5d1",
]
let frameworks = frameworkChecksums.keys.sorted()

let package = Package(
    name: "FFmpegLibav",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "FFmpeg", targets: ["FFmpeg"])],
    targets: [
        .target(
            name: "FFmpeg",
            dependencies: frameworks.map { .target(name: $0) },
            linkerSettings: [
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia", .when(platforms: [.macOS])),
                .linkedFramework("OpenGL", .when(platforms: [.macOS])),
                .linkedFramework("VideoToolbox"),
                .linkedLibrary("lzma"),
                .linkedLibrary("bz2"),
                .linkedLibrary("iconv"),
                .linkedLibrary("z"),
            ]
        ),
    ] + frameworks.map { name in
        .binaryTarget(
            name: name,
            url: "https://github.com/tylerjonesio/ffmpeg-libav-spm/releases/download/\(release)/\(name).xcframework.zip",
            checksum: frameworkChecksums[name]!
        )
    }
)
