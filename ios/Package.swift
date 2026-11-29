// swift-tools-version: 6.2
// かけら帳 iOS の「画面に依らない決まり」（App/Core）を Mac で直接テストするためのパッケージ（make unit = swift test）。
// アプリ（project.yml の App）も App/Core の同じファイルをそのままビルドする（写しを持たない）。
// UIKit・画面の型に触るテスト（書く欄の往復・モザイクの JPEG・地図のカメラ）はシミュレータの make unit-sim で回す。
import PackageDescription

let package = Package(
    name: "KakeraCore",
    platforms: [.macOS(.v26), .iOS(.v26)],
    targets: [
        // モジュール名をアプリと同じ Kakera にして、テストの @testable import Kakera をそのまま使う
        .target(name: "Kakera", path: "App/Core"),
        .testTarget(
            name: "KakeraTests",
            dependencies: ["Kakera"],
            path: "Tests",
            exclude: ["EditorRoundTripTests.swift"],
            resources: [.copy("Fixtures/rules.json")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
