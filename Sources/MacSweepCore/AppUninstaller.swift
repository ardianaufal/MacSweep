import Foundation

public struct AppUninstaller: Sendable {
    public let homeDirectory: String
    public let applicationDirectories: [String]

    public init(
        homeDirectory: String = NSHomeDirectory(),
        applicationDirectories: [String]? = nil
    ) {
        self.homeDirectory = homeDirectory
        self.applicationDirectories = applicationDirectories ?? [
            "/Applications",
            URL(fileURLWithPath: homeDirectory).appendingPathComponent("Applications").path
        ]
    }

    public func scanInstalledApps() -> [InstalledAppInfo] {
        let fm = FileManager.default
        var apps: [InstalledAppInfo] = []
        var seenPaths: Set<String> = []

        for dirPath in applicationDirectories {
            let dirURL = URL(fileURLWithPath: dirPath)
            guard let children = try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in children where url.pathExtension.lowercased() == "app" {
                let normalized = url.standardizedFileURL.path
                guard !seenPaths.contains(normalized) else { continue }
                seenPaths.insert(normalized)

                // Skip MacSweep itself so users don't accidentally uninstall it while running.
                let bundle = Bundle(url: url)
                let bundleId = bundle?.bundleIdentifier
                if bundleId == "com.ardianaufal.MacSweep" { continue }

                let displayName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                let version = bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                let appSize = DiskAnalyzer.sizeOfItem(at: url)
                let leftovers = findLeftovers(appName: displayName, bundleIdentifier: bundleId)

                apps.append(
                    InstalledAppInfo(
                        name: displayName,
                        bundleIdentifier: bundleId,
                        version: version,
                        path: normalized,
                        appSize: appSize,
                        leftovers: leftovers
                    )
                )
            }
        }

        return apps.sorted { $0.totalSize > $1.totalSize }
    }

    public func findLeftovers(appName: String, bundleIdentifier: String?) -> [AppLeftoverItem] {
        let fm = FileManager.default
        let libraryURL = URL(fileURLWithPath: homeDirectory).appendingPathComponent("Library")
        let searchLocations: [(kind: String, folder: String)] = [
            ("Application Support", "Application Support"),
            ("Caches", "Caches"),
            ("Preferences", "Preferences"),
            ("Logs", "Logs"),
            ("Containers", "Containers"),
            ("Saved State", "Saved Application State"),
            ("HTTP Storages", "HTTPStorages")
        ]

        var matchTokens: Set<String> = []
        let cleanName = appName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleanName.count >= 3 {
            matchTokens.insert(cleanName)
            matchTokens.insert(cleanName.replacingOccurrences(of: " ", with: ""))
        }
        if let bundleIdentifier, !bundleIdentifier.isEmpty {
            matchTokens.insert(bundleIdentifier.lowercased())
        }

        var results: [AppLeftoverItem] = []
        var seenPaths: Set<String> = []

        for location in searchLocations {
            let dirURL = libraryURL.appendingPathComponent(location.folder)
            guard let children = try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for child in children {
                let entryName = child.lastPathComponent
                let lower = entryName.lowercased()
                let isMatch = matchTokens.contains { token in
                    lower == token
                        || lower == "\(token).plist"
                        || lower == "\(token).savedstate"
                        || lower.hasPrefix("\(token).")
                }
                guard isMatch else { continue }
                let path = child.standardizedFileURL.path
                guard !seenPaths.contains(path) else { continue }
                guard SafetyGuard.isPathSafeToClean(path, homeDirectory: homeDirectory) else { continue }
                seenPaths.insert(path)

                let size = DiskAnalyzer.sizeOfItem(at: child)
                results.append(
                    AppLeftoverItem(
                        name: entryName,
                        path: path,
                        kind: location.kind,
                        size: size
                    )
                )
            }
        }

        return results.sorted { $0.size > $1.size }
    }
}
