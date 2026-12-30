// swift-tools-version: 6.0
import PackageDescription

// Suite hôte : mêmes sources et tests partagés que le projet Xcode, sans les
// services iOS/watchOS exigeant un appareil ou un simulateur.
let package = Package(
    name: "iWorkoutHostTests",
    defaultLocalization: "fr",
    platforms: [.macOS(.v14)],
    products: [.library(name: "iWorkoutShared", targets: ["iWorkoutShared"])],
    targets: [
        .target(
            name: "iWorkoutShared",
            path: "Shared",
            exclude: [
                "Compass/CompassService.swift",
                "Engine/ConnectivityMonitor.swift",
                "Engine/HKSampleBatch.swift",
                "Engine/HealthKitAuthorization.swift",
                "Engine/HealthKitDiagnostics.swift",
                "Engine/HealthKitWorkoutService.swift",
                "Engine/WorkoutEngine.swift",
                "Location",
                "Sync/SyncCoordinator.swift",
                "Weather/WatchWeatherService.swift"
            ],
            sources: [
                "Localization/AppLanguage.swift", "Localization/Translation.swift", "Models", "Metrics", "Formats", "Store", "GPS", "Replay", "Export", "Demo",
                "Engine/WorkoutState.swift", "Engine/HealthKitSafeUnits.swift",
                "Compass/HeadingTracker.swift", "Weather/WeatherPresentation.swift",
                "Weather/ArchiveWeatherService.swift", "Weather/AirQualityService.swift", "Weather/WeatherOutlook.swift",
                "Sync/SyncMessage.swift", "Sync/SyncChunker.swift", "Sync/SessionConflictResolver.swift"
            ],
            resources: [.process("Localization/en.json"), .process("Localization/es.json")]
        ),
        .testTarget(
            name: "iWorkoutSharedTests",
            dependencies: ["iWorkoutShared"],
            path: "Tests/iWorkoutSharedTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
