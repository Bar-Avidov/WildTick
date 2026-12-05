// swift-tools-version:5.10
// Package.swift — tells the Swift build tool what this project is:
// one Mac app ("executable") called WildTick, needing macOS 14 or newer.
import PackageDescription

let package = Package(
    name: "WildTick",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "WildTick",
            path: "Sources/WildTick"
        )
    ]
)
