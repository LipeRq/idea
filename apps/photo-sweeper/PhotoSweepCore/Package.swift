// swift-tools-version:5.9
// 写真の判定ロジック(似た写真のまとめ方・ベスト1枚の選び方・削除候補の条件・仕分けの記録)。
// iPhone の機能(PhotoKit・Vision)に依存しないので、Mac や Linux でテストできる。
import PackageDescription

let package = Package(
    name: "PhotoSweepCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "PhotoSweepCore", targets: ["PhotoSweepCore"])],
    targets: [
        .target(name: "PhotoSweepCore"),
        .testTarget(name: "PhotoSweepCoreTests", dependencies: ["PhotoSweepCore"]),
    ]
)
