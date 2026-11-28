import Foundation

public struct CleanerEngine: Sendable {
    public let homeDirectory: String

    public init(homeDirectory: String = NSHomeDirectory()) {
        self.homeDirectory = homeDirectory
    }

    public func clean(
        paths: [(path: String, size: Int64)],
        dryRun: Bool,
        moveToTrash: Bool,
        progress: (@Sendable (Int, Int, String) -> Void)? = nil
    ) -> CleanSummary {
        let fm = FileManager.default
        var bytesReclaimed: Int64 = 0
        var itemsCleaned = 0
        var failures: [CleanFailure] = []

        for (index, entry) in paths.enumerated() {
            progress?(index + 1, paths.count, entry.path)

            guard SafetyGuard.isPathSafeToClean(entry.path, homeDirectory: homeDirectory) else {
                failures.append(CleanFailure(path: entry.path, reason: "Blocked by SafetyGuard"))
                continue
            }

            let url = URL(fileURLWithPath: entry.path)
            guard fm.fileExists(atPath: url.path) else {
                continue
            }

            if dryRun {
                bytesReclaimed += entry.size
                itemsCleaned += 1
                continue
            }

            do {
                let isAlreadyInTrash = url.path.hasPrefix("\(homeDirectory)/.Trash/")
                if moveToTrash && !isAlreadyInTrash {
                    try fm.trashItem(at: url, resultingItemURL: nil)
                } else {
                    try fm.removeItem(at: url)
                }
                bytesReclaimed += entry.size
                itemsCleaned += 1
            } catch {
                failures.append(CleanFailure(path: entry.path, reason: error.localizedDescription))
            }
        }

        return CleanSummary(
            bytesReclaimed: bytesReclaimed,
            itemsCleaned: itemsCleaned,
            failures: failures,
            wasDryRun: dryRun,
            movedToTrash: moveToTrash
        )
    }
}
