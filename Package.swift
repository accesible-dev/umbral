// swift-tools-version:5.9
// Umbral — Windows 11 ARM accesible en Mac con Apple Silicon.
// SPDX-License-Identifier: MIT

import PackageDescription

let package = Package(
    name: "Umbral",
    defaultLocalization: "es",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Umbral", targets: ["Umbral"]),
        .library(name: "UmbralCore", targets: ["UmbralCore"])
    ],
    targets: [
        // Lógica sin interfaz: modelo, QEMU, QMP, respuestas desatendidas,
        // descargas, puente con Windows, teclado. Se puede probar con XCTest.
        .target(
            name: "UmbralCore",
            path: "Sources/UmbralCore"
        ),
        // Aplicación SwiftUI + AppKit.
        .executableTarget(
            name: "Umbral",
            dependencies: ["UmbralCore"],
            path: "Sources/Umbral"
        ),
        .testTarget(
            name: "UmbralCoreTests",
            dependencies: ["UmbralCore"],
            path: "Tests/UmbralCoreTests"
        )
    ]
)
