import Foundation

public struct JunkScanner: Sendable {
    public let homeDirectory: String

    public init(homeDirectory: String = NSHomeDirectory()) {
        self.homeDirectory = homeDirectory
    }

    public func scanCategory(_ category: CleanupCategory) -> [ScanItem] {
        switch category {
        case .systemCaches:
            return scanSystemCaches()
        case .userLogs:
            return scanUserLogs()
        case .developerJunk:
            return scanDeveloperJunk()
        case .adobeCaches:
            return scanAdobeCaches()
        case .browserCaches:
            return scanBrowserCaches()
        case .trash:
            return scanTrash()
        case .oldInstallers:
            return scanOldInstallers()
        }
    }

    public func scanAllCategories(
        progress: (@Sendable (CleanupCategory, Int, Int) -> Void)? = nil
    ) -> [CleanupCategory: [ScanItem]] {
        let categories = CleanupCategory.allCases
        var results: [CleanupCategory: [ScanItem]] = [:]
        for (idx, category) in categories.enumerated() {
            progress?(category, idx, categories.count)
            results[category] = scanCategory(category)
        }
        return results
    }

    private func scanSystemCaches() -> [ScanItem] {
        let cachesURL = homeURL.appendingPathComponent("Library/Caches")
        let browserBundlePrefixes = [
            "Google",
            "com.google.Chrome",
            "com.apple.Safari",
            "org.mozilla.firefox",
            "Firefox",
            "company.thebrowser.Browser",
            "com.brave.Browser",
            "com.microsoft.edgemac"
        ]
        let devCacheNames: Set<String> = ["Homebrew", "CocoaPods", "pip", "org.swift.swiftpm"]

        return listChildItems(in: cachesURL, category: .systemCaches, minSize: 1024 * 100) { name in
            if SafetyGuard.isProtectedCacheEntry(name) { return false }
            if devCacheNames.contains(name) { return false }
            if Self.isAdobeCacheName(name) { return false }
            for prefix in browserBundlePrefixes where name.hasPrefix(prefix) {
                return false
            }
            return true
        }
    }

    private static func isAdobeCacheName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower == "adobe"
            || lower.hasPrefix("adobe ")
            || lower.hasPrefix("com.adobe.")
    }

    private func scanAdobeCaches() -> [ScanItem] {
        let fm = FileManager.default
        var items: [ScanItem] = []
        var seenPaths: Set<String> = []

        let knownTargets: [(name: String, relativePath: String)] = [
            ("Adobe Media Cache", "Library/Application Support/Adobe/Common/Media Cache"),
            ("Adobe Media Cache Files", "Library/Application Support/Adobe/Common/Media Cache Files"),
            ("Adobe Audio Peak Files", "Library/Application Support/Adobe/Common/Peak Files"),
            ("Adobe Team Projects Cache", "Library/Application Support/Adobe/Common/Team Projects Cache"),
            ("Adobe DynamicLink Cache", "Library/Application Support/Adobe/Common/DynamicLinkMediaServer"),
            ("Adobe Caches", "Library/Caches/Adobe"),
            ("Adobe Camera Raw Cache", "Library/Caches/Adobe Camera Raw"),
            ("Adobe Camera Raw 2 Cache", "Library/Caches/Adobe Camera Raw 2"),
            ("Adobe Logs", "Library/Logs/Adobe")
        ]

        for target in knownTargets {
            let url = homeURL.appendingPathComponent(target.relativePath)
            let normalized = url.standardizedFileURL.path
            guard !seenPaths.contains(normalized) else { continue }
            guard fm.fileExists(atPath: normalized) else { continue }
            guard SafetyGuard.isPathSafeToClean(normalized, homeDirectory: homeDirectory) else { continue }
            let size = DiskAnalyzer.sizeOfItem(at: url)
            guard size > 0 else { continue }
            seenPaths.insert(normalized)
            items.append(
                ScanItem(
                    name: target.name,
                    path: normalized,
                    size: size,
                    category: .adobeCaches,
                    lastModified: DiskAnalyzer.modificationDate(at: url),
                    safety: .safe,
                    isSelected: true
                )
            )
        }

        // Individual com.adobe.* caches in ~/Library/Caches
        let cachesURL = homeURL.appendingPathComponent("Library/Caches")
        if let children = try? fm.contentsOfDirectory(
            at: cachesURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) {
            for child in children {
                let name = child.lastPathComponent
                guard Self.isAdobeCacheName(name) else { continue }
                let normalized = child.standardizedFileURL.path
                guard !seenPaths.contains(normalized) else { continue }
                guard SafetyGuard.isPathSafeToClean(normalized, homeDirectory: homeDirectory) else { continue }
                let size = DiskAnalyzer.sizeOfItem(at: child)
                guard size > 0 else { continue }
                seenPaths.insert(normalized)
                items.append(
                    ScanItem(
                        name: name,
                        path: normalized,
                        size: size,
                        category: .adobeCaches,
                        lastModified: DiskAnalyzer.modificationDate(at: child),
                        safety: .safe,
                        isSelected: true
                    )
                )
            }
        }

        // Adobe temporary files in the user's temporary directory (e.g., Photoshop Temp*, Adobe*)
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
        if let tempChildren = try? fm.contentsOfDirectory(
            at: tempDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: []
        ) {
            for child in tempChildren {
                let name = child.lastPathComponent
                let lower = name.lowercased()
                guard lower.hasPrefix("adobe")
                    || lower.hasPrefix("photoshop temp")
                    || lower.hasPrefix("com.adobe.") else { continue }
                let normalized = child.standardizedFileURL.path
                guard !seenPaths.contains(normalized) else { continue }
                guard SafetyGuard.isPathSafeToClean(normalized, homeDirectory: homeDirectory) else { continue }
                let size = DiskAnalyzer.sizeOfItem(at: child)
                guard size > 0 else { continue }
                seenPaths.insert(normalized)
                items.append(
                    ScanItem(
                        name: "Temp: \(name)",
                        path: normalized,
                        size: size,
                        category: .adobeCaches,
                        lastModified: DiskAnalyzer.modificationDate(at: child),
                        safety: .safe,
                        isSelected: true
                    )
                )
            }
        }

        return items.sorted { $0.size > $1.size }
    }

    private func scanUserLogs() -> [ScanItem] {
        let logsURL = homeURL.appendingPathComponent("Library/Logs")
        return listChildItems(in: logsURL, category: .userLogs, minSize: 1024 * 10)
    }

    private func scanDeveloperJunk() -> [ScanItem] {
        let targets: [(name: String, relativePath: String, safety: SafetyLevel)] = [
            ("Xcode DerivedData", "Library/Developer/Xcode/DerivedData", .safe),
            ("Xcode Archives", "Library/Developer/Xcode/Archives", .review),
            ("Xcode iOS DeviceSupport", "Library/Developer/Xcode/iOS DeviceSupport", .review),
            ("CoreSimulator Caches", "Library/Developer/CoreSimulator/Caches", .safe),
            ("SwiftPM Cache", "Library/Caches/org.swift.swiftpm", .safe),
            ("Homebrew Cache", "Library/Caches/Homebrew", .safe),
            ("CocoaPods Cache", "Library/Caches/CocoaPods", .safe),
            ("npm Cache", ".npm/_cacache", .safe),
            ("Yarn Cache", "Library/Caches/Yarn", .safe),
            ("pnpm Store", "Library/pnpm/store", .review),
            ("pip Cache", "Library/Caches/pip", .safe),
            ("pip Cache (~/.cache/pip)", ".cache/pip", .safe),
            ("Gradle Caches", ".gradle/caches", .safe),
            ("Cargo Registry Cache", ".cargo/registry/cache", .safe)
        ]

        let fm = FileManager.default
        var items: [ScanItem] = []

        for target in targets {
            let url = homeURL.appendingPathComponent(target.relativePath)
            guard fm.fileExists(atPath: url.path) else { continue }
            guard SafetyGuard.isPathSafeToClean(url.path, homeDirectory: homeDirectory) else { continue }
            let size = DiskAnalyzer.sizeOfItem(at: url)
            guard size > 0 else { continue }
            items.append(
                ScanItem(
                    name: target.name,
                    path: url.path,
                    size: size,
                    category: .developerJunk,
                    lastModified: DiskAnalyzer.modificationDate(at: url),
                    safety: target.safety,
                    isSelected: target.safety == .safe
                )
            )
        }

        return items.sorted { $0.size > $1.size }
    }

    private func scanBrowserCaches() -> [ScanItem] {
        let targets: [(name: String, relativePath: String)] = [
            ("Google Chrome Cache", "Library/Caches/Google/Chrome"),
            ("Google Chrome Default Cache", "Library/Caches/com.google.Chrome"),
            ("Safari Cache", "Library/Caches/com.apple.Safari"),
            ("Firefox Cache", "Library/Caches/Firefox"),
            ("Arc Browser Cache", "Library/Caches/company.thebrowser.Browser"),
            ("Brave Browser Cache", "Library/Caches/BraveSoftware/Brave-Browser"),
            ("Microsoft Edge Cache", "Library/Caches/com.microsoft.edgemac")
        ]

        let fm = FileManager.default
        var items: [ScanItem] = []

        for target in targets {
            let url = homeURL.appendingPathComponent(target.relativePath)
            guard fm.fileExists(atPath: url.path) else { continue }
            guard SafetyGuard.isPathSafeToClean(url.path, homeDirectory: homeDirectory) else { continue }
            let size = DiskAnalyzer.sizeOfItem(at: url)
            guard size > 0 else { continue }
            items.append(
                ScanItem(
                    name: target.name,
                    path: url.path,
                    size: size,
                    category: .browserCaches,
                    lastModified: DiskAnalyzer.modificationDate(at: url),
                    safety: .safe,
                    isSelected: true
                )
            )
        }

        return items.sorted { $0.size > $1.size }
    }

    private func scanTrash() -> [ScanItem] {
        let trashURL = homeURL.appendingPathComponent(".Trash")
        return listChildItems(in: trashURL, category: .trash, minSize: 1)
    }

    private func scanOldInstallers(olderThanDays: Int = 30) -> [ScanItem] {
        let downloadsURL = homeURL.appendingPathComponent("Downloads")
        let fm = FileManager.default
        let installerExtensions: Set<String> = ["dmg", "pkg", "mpkg", "iso"]
        let cutoff = Calendar.current.date(byAdding: .day, value: -olderThanDays, to: Date()) ?? Date()

        guard let children = try? fm.contentsOfDirectory(
            at: downloadsURL,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var items: [ScanItem] = []
        for url in children {
            let ext = url.pathExtension.lowercased()
            guard installerExtensions.contains(ext) else { continue }
            guard SafetyGuard.isPathSafeToClean(url.path, homeDirectory: homeDirectory) else { continue }
            let modified = DiskAnalyzer.modificationDate(at: url)
            if let modified, modified > cutoff {
                continue
            }
            let size = DiskAnalyzer.sizeOfItem(at: url)
            guard size > 0 else { continue }
            items.append(
                ScanItem(
                    name: url.lastPathComponent,
                    path: url.path,
                    size: size,
                    category: .oldInstallers,
                    lastModified: modified,
                    safety: .review,
                    isSelected: false
                )
            )
        }

        return items.sorted { $0.size > $1.size }
    }

    /// Finds large files (>= minBytes) across common user directories without entering ~/Library or hidden dirs.
    public func scanLargeFiles(minBytes: Int64 = 100 * 1024 * 1024, maxResults: Int = 150) -> [LargeFileItem] {
        let fm = FileManager.default
        let searchFolders = ["Downloads", "Desktop", "Documents", "Movies", "Pictures", "Music"]
        let resourceKeys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .isDirectoryKey,
            .totalFileAllocatedSizeKey,
            .fileSizeKey,
            .contentModificationDateKey
        ]

        var found: [LargeFileItem] = []

        for folder in searchFolders {
            let root = homeURL.appendingPathComponent(folder)
            guard fm.fileExists(atPath: root.path) else { continue }
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: Array(resourceKeys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true }
            ) else { continue }

            for case let fileURL as URL in enumerator {
                guard let values = try? fileURL.resourceValues(forKeys: resourceKeys) else { continue }
                if values.isSymbolicLink == true || values.isRegularFile != true { continue }
                let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                guard size >= minBytes else { continue }
                found.append(
                    LargeFileItem(
                        name: fileURL.lastPathComponent,
                        path: fileURL.path,
                        size: size,
                        lastModified: values.contentModificationDate
                    )
                )
            }
        }

        found.sort { $0.size > $1.size }
        if found.count > maxResults {
            return Array(found.prefix(maxResults))
        }
        return found
    }

    private func listChildItems(
        in directory: URL,
        category: CleanupCategory,
        minSize: Int64,
        filter: ((String) -> Bool)? = nil
    ) -> [ScanItem] {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var items: [ScanItem] = []
        for child in children {
            let name = child.lastPathComponent
            if let filter, !filter(name) { continue }
            guard SafetyGuard.isPathSafeToClean(child.path, homeDirectory: homeDirectory) else { continue }
            let size = DiskAnalyzer.sizeOfItem(at: child)
            guard size >= minSize else { continue }
            items.append(
                ScanItem(
                    name: name,
                    path: child.path,
                    size: size,
                    category: category,
                    lastModified: DiskAnalyzer.modificationDate(at: child)
                )
            )
        }

        return items.sorted { $0.size > $1.size }
    }

    private var homeURL: URL {
        URL(fileURLWithPath: homeDirectory)
    }
}
