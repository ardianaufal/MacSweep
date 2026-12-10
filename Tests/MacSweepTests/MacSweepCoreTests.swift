import XCTest
@testable import MacSweepCore

final class MacSweepCoreTests: XCTestCase {
    private var tempHome: URL!

    override func setUpWithError() throws {
        tempHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacSweepTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempHome, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempHome, FileManager.default.fileExists(atPath: tempHome.path) {
            try? FileManager.default.removeItem(at: tempHome)
        }
    }

    func testSafetyGuardBlocksCriticalPaths() {
        let home = tempHome.path
        XCTAssertFalse(SafetyGuard.isPathSafeToClean("/", homeDirectory: home))
        XCTAssertFalse(SafetyGuard.isPathSafeToClean("/System", homeDirectory: home))
        XCTAssertFalse(SafetyGuard.isPathSafeToClean("/System/Library/Caches", homeDirectory: home))
        XCTAssertFalse(SafetyGuard.isPathSafeToClean("/Applications", homeDirectory: home))
        XCTAssertFalse(SafetyGuard.isPathSafeToClean(home, homeDirectory: home))
        XCTAssertFalse(SafetyGuard.isPathSafeToClean("\(home)/Library", homeDirectory: home))
        XCTAssertFalse(SafetyGuard.isPathSafeToClean("\(home)/Library/Caches", homeDirectory: home))
        XCTAssertFalse(SafetyGuard.isPathSafeToClean("\(home)/Documents", homeDirectory: home))
        XCTAssertFalse(SafetyGuard.isPathSafeToClean("\(home)/.Trash", homeDirectory: home))
    }

    func testSafetyGuardAllowsChildCachePaths() {
        let home = tempHome.path
        XCTAssertTrue(SafetyGuard.isPathSafeToClean("\(home)/Library/Caches/com.example.App", homeDirectory: home))
        XCTAssertTrue(SafetyGuard.isPathSafeToClean("\(home)/Library/Logs/example.log", homeDirectory: home))
        XCTAssertTrue(SafetyGuard.isPathSafeToClean("\(home)/.Trash/old-file.zip", homeDirectory: home))
    }

    func testSafetyGuardProtectsCloudCaches() {
        XCTAssertTrue(SafetyGuard.isProtectedCacheEntry("com.apple.bird"))
        XCTAssertTrue(SafetyGuard.isProtectedCacheEntry("com.apple.cloudd"))
        XCTAssertFalse(SafetyGuard.isProtectedCacheEntry("com.example.thirdparty"))
    }

    func testJunkScannerFindsCachesAndDeveloperJunk() throws {
        let fm = FileManager.default
        let appCacheDir = tempHome.appendingPathComponent("Library/Caches/com.example.Demo")
        try fm.createDirectory(at: appCacheDir, withIntermediateDirectories: true)
        let cacheFile = appCacheDir.appendingPathComponent("blob.bin")
        try Data(repeating: 0xAB, count: 200 * 1024).write(to: cacheFile)

        let derivedData = tempHome.appendingPathComponent("Library/Developer/Xcode/DerivedData/MyApp")
        try fm.createDirectory(at: derivedData, withIntermediateDirectories: true)
        try Data(repeating: 0xCD, count: 64 * 1024).write(to: derivedData.appendingPathComponent("build.o"))

        let scanner = JunkScanner(homeDirectory: tempHome.path)
        let caches = scanner.scanCategory(.systemCaches)
        XCTAssertEqual(caches.count, 1)
        XCTAssertEqual(caches.first?.name, "com.example.Demo")
        XCTAssertGreaterThan(caches.first?.size ?? 0, 0)

        let devJunk = scanner.scanCategory(.developerJunk)
        XCTAssertEqual(devJunk.count, 1)
        XCTAssertEqual(devJunk.first?.name, "Xcode DerivedData")
    }

    func testCleanerEngineDryRunDoesNotDeleteFiles() throws {
        let targetDir = tempHome.appendingPathComponent("Library/Logs/demo")
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let fileURL = targetDir.appendingPathComponent("app.log")
        try Data(repeating: 0x41, count: 4096).write(to: fileURL)

        let engine = CleanerEngine(homeDirectory: tempHome.path)
        let summary = engine.clean(
            paths: [(path: fileURL.path, size: 4096)],
            dryRun: true,
            moveToTrash: false
        )

        XCTAssertTrue(summary.wasDryRun)
        XCTAssertEqual(summary.itemsCleaned, 1)
        XCTAssertEqual(summary.bytesReclaimed, 4096)
        XCTAssertTrue(summary.failures.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testCleanerEngineDeletesSafeFilesAndBlocksUnsafePaths() throws {
        let targetDir = tempHome.appendingPathComponent("Library/Logs/demo")
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let fileURL = targetDir.appendingPathComponent("removable.log")
        try Data(repeating: 0x42, count: 8192).write(to: fileURL)

        let engine = CleanerEngine(homeDirectory: tempHome.path)
        let summary = engine.clean(
            paths: [
                (path: fileURL.path, size: 8192),
                (path: tempHome.path, size: 100)
            ],
            dryRun: false,
            moveToTrash: false
        )

        XCTAssertFalse(summary.wasDryRun)
        XCTAssertEqual(summary.itemsCleaned, 1)
        XCTAssertEqual(summary.bytesReclaimed, 8192)
        XCTAssertEqual(summary.failures.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempHome.path))
    }

    func testJunkScannerFindsAdobeCachesWithoutDoubleCounting() throws {
        let fm = FileManager.default
        let mediaCache = tempHome.appendingPathComponent("Library/Application Support/Adobe/Common/Media Cache Files")
        try fm.createDirectory(at: mediaCache, withIntermediateDirectories: true)
        try Data(repeating: 0xAA, count: 150 * 1024).write(to: mediaCache.appendingPathComponent("clip.cfa"))

        let psCache = tempHome.appendingPathComponent("Library/Caches/com.adobe.Photoshop")
        try fm.createDirectory(at: psCache, withIntermediateDirectories: true)
        try Data(repeating: 0xBB, count: 150 * 1024).write(to: psCache.appendingPathComponent("cache.dat"))

        let scanner = JunkScanner(homeDirectory: tempHome.path)
        let adobeItems = scanner.scanCategory(.adobeCaches)
        XCTAssertTrue(adobeItems.contains { $0.name == "Adobe Media Cache Files" })
        XCTAssertTrue(adobeItems.contains { $0.name == "com.adobe.Photoshop" })

        let systemCaches = scanner.scanCategory(.systemCaches)
        XCTAssertFalse(systemCaches.contains { $0.name == "com.adobe.Photoshop" })
    }

    func testTemperatureUnitFormatting() {
        XCTAssertEqual(TemperatureUnit.celsius.format(nil), "—")
        XCTAssertEqual(TemperatureUnit.fahrenheit.format(nil), "—")
        XCTAssertEqual(TemperatureUnit.celsius.format(52.4), "52°C")
        XCTAssertEqual(TemperatureUnit.fahrenheit.format(0.0), "32°F")
        XCTAssertEqual(TemperatureUnit.fahrenheit.format(100.0), "212°F")
    }

    func testThroughputFormatting() {
        XCTAssertEqual(TelemetryFormatter.throughput(0), "0 B/s")
        XCTAssertEqual(TelemetryFormatter.throughput(512), "512 B/s")
        XCTAssertEqual(TelemetryFormatter.throughput(10 * 1024), "10 KB/s")
        XCTAssertEqual(TelemetryFormatter.throughput(12.5 * 1024 * 1024), "12.5 MB/s")
        XCTAssertEqual(TelemetryFormatter.throughput(1.5 * 1024 * 1024 * 1024), "1.50 GB/s")
    }

    func testCPUUsageDeltaCalculation() {
        let prev: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) = (100, 50, 850, 0)
        let curr: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) = (250, 100, 1650, 0)
        // delta: user=150, sys=50, idle=800, total=1000 => usage=20%, user=15%, sys=5%, idle=80%
        let result = TelemetryFormatter.computeCPUUsage(previous: prev, current: curr)
        XCTAssertEqual(result.usage, 20.0, accuracy: 0.001)
        XCTAssertEqual(result.user, 15.0, accuracy: 0.001)
        XCTAssertEqual(result.system, 5.0, accuracy: 0.001)
        XCTAssertEqual(result.idle, 80.0, accuracy: 0.001)

        let zero = TelemetryFormatter.computeCPUUsage(previous: curr, current: curr)
        XCTAssertEqual(zero.usage, 0.0, accuracy: 0.001)
        XCTAssertEqual(zero.idle, 100.0, accuracy: 0.001)
    }

    func testBatteryHealthCalculationAndSystemProfilerParsing() throws {
        // Apple Silicon normalized MaxCapacity == 100 must be ignored so we never compute 100/4790 = 2%
        XCTAssertNil(TelemetryFormatter.computeBatteryHealthPercent(maxCapacity: 100, designCapacity: 4790))

        let pct = TelemetryFormatter.computeBatteryHealthPercent(maxCapacity: 4500, designCapacity: 5000)
        XCTAssertNotNil(pct)
        XCTAssertEqual(pct ?? 0, 90.0, accuracy: 0.001)

        let clamped = TelemetryFormatter.computeBatteryHealthPercent(maxCapacity: 5100, designCapacity: 5000)
        XCTAssertEqual(clamped ?? 0, 100.0, accuracy: 0.001)

        let sampleJSON = """
        {
          "SPPowerDataType": [
            {
              "_name": "spbattery_information",
              "sppower_battery_health_info": {
                "sppower_battery_cycle_count": 142,
                "sppower_battery_health": "Normal",
                "sppower_battery_health_maximum_capacity": "94%"
              }
            }
          ]
        }
        """
        let parsed = TelemetryFormatter.parseSystemProfilerBattery(jsonData: Data(sampleJSON.utf8))
        XCTAssertEqual(parsed.maxCapacityPercent ?? 0, 94.0, accuracy: 0.001)
        XCTAssertEqual(parsed.condition, "Normal")
    }

    func testSSDHealthPercentageComputation() {
        XCTAssertEqual(TelemetryFormatter.computeSSDHealthPercent(percentageUsed: 0), 100)
        XCTAssertEqual(TelemetryFormatter.computeSSDHealthPercent(percentageUsed: 3), 97)
        XCTAssertEqual(TelemetryFormatter.computeSSDHealthPercent(percentageUsed: 120), 0)
    }

    func testSystemMonitorSmokeDoesNotCrash() {
        let monitor = SystemMonitor()
        let snapshot = monitor.sampleFastMetrics()
        XCTAssertGreaterThan(snapshot.cpu.logicalCores, 0)
        XCTAssertGreaterThan(snapshot.ram.totalBytes, 0)
        XCTAssertGreaterThanOrEqual(snapshot.cpu.usagePercent, 0)
        XCTAssertLessThanOrEqual(snapshot.cpu.usagePercent, 100)
        XCTAssertGreaterThanOrEqual(snapshot.ram.usagePercent, 0)
        XCTAssertLessThanOrEqual(snapshot.ram.usagePercent, 100)
        XCTAssertGreaterThanOrEqual(snapshot.ssd.loadPercent, 0)
        XCTAssertLessThanOrEqual(snapshot.ssd.loadPercent, 100)

        let ssdHealth = monitor.sampleSSDHealth()
        XCTAssertFalse(ssdHealth.status.isEmpty)

        let batteryHealth = monitor.sampleBatteryHealth()
        XCTAssertFalse(batteryHealth.condition.isEmpty)
    }
}
