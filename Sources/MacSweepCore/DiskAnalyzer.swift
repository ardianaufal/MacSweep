import Foundation

public enum DiskAnalyzer {
    public static func currentDiskUsage(for path: String = NSHomeDirectory()) -> DiskUsageInfo {
        let url = URL(fileURLWithPath: path)
        do {
            let values = try url.resourceValues(forKeys: [
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey,
                .volumeNameKey
            ])
            let total = Int64(values.volumeTotalCapacity ?? 0)
            let available: Int64
            if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 {
                available = important
            } else {
                available = Int64(values.volumeAvailableCapacity ?? 0)
            }
            let volumeName = values.volumeName ?? "Macintosh HD"
            return DiskUsageInfo(totalBytes: total, availableBytes: available, volumeName: volumeName)
        } catch {
            return DiskUsageInfo(totalBytes: 0, availableBytes: 0, volumeName: "Macintosh HD")
        }
    }

    /// Computes total allocated size for a file or directory without following symlinks.
    public static func sizeOfItem(at url: URL) -> Int64 {
        let fm = FileManager.default
        let resourceKeys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey
        ]

        guard let rootValues = try? url.resourceValues(forKeys: resourceKeys) else {
            return 0
        }

        if rootValues.isSymbolicLink == true {
            return 0
        }

        if rootValues.isRegularFile == true {
            return Int64(
                rootValues.totalFileAllocatedSize
                ?? rootValues.fileAllocatedSize
                ?? rootValues.fileSize
                ?? 0
            )
        }

        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: Array(resourceKeys),
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return 0
        }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: resourceKeys) else {
                continue
            }
            if values.isSymbolicLink == true {
                continue
            }
            if values.isRegularFile == true {
                total += Int64(
                    values.totalFileAllocatedSize
                    ?? values.fileAllocatedSize
                    ?? values.fileSize
                    ?? 0
                )
            }
        }
        return total
    }

    public static func modificationDate(at url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    public static func hasFullDiskAccess(homeDirectory: String = NSHomeDirectory()) -> Bool {
        let fm = FileManager.default
        let safariDir = URL(fileURLWithPath: homeDirectory)
            .appendingPathComponent("Library/Safari")
        let trashDir = URL(fileURLWithPath: homeDirectory)
            .appendingPathComponent(".Trash")

        if fm.fileExists(atPath: safariDir.path) {
            return (try? fm.contentsOfDirectory(atPath: safariDir.path)) != nil
        }
        if fm.fileExists(atPath: trashDir.path) {
            return (try? fm.contentsOfDirectory(atPath: trashDir.path)) != nil
        }
        return true
    }
}
