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
}
