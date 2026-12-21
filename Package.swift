// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchFluid",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "NotchFluid",
            path: "Sources/NotchFluid",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("AppKit"), .linkedFramework("SwiftUI"),
                .linkedFramework("AVFoundation"), .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"), .linkedFramework("EventKit"),
                .linkedFramework("Carbon"), .linkedFramework("IOKit"), .linkedFramework("QuartzCore"), .linkedFramework("CoreAudio"), .linkedFramework("Accelerate"),
                .linkedFramework("AudioToolbox"), .linkedFramework("Quartz"), .linkedFramework("QuickLookThumbnailing"), .linkedFramework("ApplicationServices")
            ]
        )
    ]
)
