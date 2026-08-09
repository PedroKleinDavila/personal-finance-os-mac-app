// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "PersonalFinanceOSMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "PersonalFinanceOSMac", targets: ["PersonalFinanceOSMac"])
    ],
    targets: [
        .executableTarget(
            name: "PersonalFinanceOSMac",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
