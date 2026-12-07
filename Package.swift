// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CreateVideo",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "App",
            path: ".",
            exclude: [
                "build_and_run.sh",
                "release.sh",
                "AppIcon.icns",
                "Gemini_Generated_Image_w2luc2w2luc2w2lu.png",
                "CreateVideo-v1.0.1.dmg",
                "CreateVideo-v1.2.1.dmg",
                "CreateVideo.app",
                "Resources/CreateVideo.svg", "README.md", "Scripts", "Tests", "Livraison", "AGENTS.md"
            ],
            sources: [
                "Models",
                "Services",
                "ViewModels",
                "Views",
                "CreateVideoApp.swift"
            ],
            resources: [
                .copy("Resources/CreateVideoMark.png"), .copy("Resources/Template_Montage_Video"), .copy("Resources/Outfit.ttf"), .copy("Resources/Outfit-OFL.txt")
            ]
        ),
        .testTarget(name: "AppTests", dependencies: ["App"], path: "Tests")
    ]
)
