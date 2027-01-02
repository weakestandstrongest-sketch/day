// swift-tools-version: 6.1
// ひび手帳のキーボードの、画面を持たない部分（変換・区切り・日本語と英語の見分け）。
// 変換エンジンは AzooKeyKanaKanjiConverter（MIT）、辞書は azooKey_dictionary_storage（Apache-2.0）。Linux でも試験できる。
import PackageDescription

let package = Package(
    name: "HibiKeys",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "HibiKeysCore", targets: ["HibiKeysCore"])],
    dependencies: [
        .package(url: "https://github.com/azooKey/AzooKeyKanaKanjiConverter", revision: "6da817432df43103904332a237a424a1ff015d14")
    ],
    targets: [
        // 前の文を見て候補を並べ直す、小さな言語モデルの計算
        .target(name: "HibiLM", cSettings: [.unsafeFlags(["-O3"])]),
        .target(
            name: "HibiKeysCore",
            dependencies: [.product(name: "KanaKanjiConverterModuleWithDefaultDictionary", package: "AzooKeyKanaKanjiConverter"), "HibiLM"],
            resources: [.copy("Resources/english.txt"), .copy("Resources/english-us.txt"), .copy("Resources/english-uk.txt"), .copy("Resources/model")],
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "HibiKeysCoreTests", dependencies: ["HibiKeysCore"], swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
