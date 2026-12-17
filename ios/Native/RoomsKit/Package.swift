// swift-tools-version:5.10
// What the app, the widget and the share extension share: the pillar tables as Swift
// types, the Supabase and worker clients, score and character logic, and the demo.
// Kept free of SwiftUI so its logic runs (and is tested) anywhere Swift does.
import PackageDescription

let package = Package(
    name: "RoomsKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "RoomsKit", targets: ["RoomsKit"])],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift", from: "2.24.0"),
    ],
    targets: [
        .target(name: "RoomsKit", dependencies: [.product(name: "Supabase", package: "supabase-swift")]),
        .testTarget(name: "RoomsKitTests", dependencies: ["RoomsKit"]),
    ]
)
