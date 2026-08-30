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
                "video-suite-website",
                "CreateVideo-v1.0.0.dmg",
                "CreateVideo-v1.0.1.dmg",
                "CreateVideo-v1.0.2.dmg",
                "CreateVideo.app",
                "README.md"
            ],
            sources: [
                "Models",
                "Services",
                "ViewModels",
                "Views",
                "CreateVideoApp.swift"
            ],
            resources: [
                .copy("Resources/Template_Montage_Video")
            ]
        )
    ]
)
