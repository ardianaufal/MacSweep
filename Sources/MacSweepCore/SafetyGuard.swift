import Foundation

/// Prevents accidental deletion of critical macOS system directories or user root folders.
public enum SafetyGuard {
    private static let forbiddenExactPaths: Set<String> = [
        "/",
        "/System",
        "/Library",
        "/Users",
        "/Applications",
        "/usr",
        "/bin",
        "/sbin",
        "/etc",
        "/var",
        "/private",
        "/Volumes",
        "/cores",
        "/opt",
        "/dev"
    ]

    private static let protectedSystemPrefixes: [String] = [
        "/System/",
        "/usr/",
        "/bin/",
        "/sbin/",
        "/private/var/db/",
        "/Library/Apple/"
    ]

    private static let protectedCacheIdentifiers: Set<String> = [
        "com.apple.bird",
        "com.apple.cloudd",
        "com.apple.nsurlsessiond",
        "com.apple.HomeKit",
        "com.apple.iCloudHelper",
        "CloudKit",
        "FamilyCircle",
        "com.apple.security"
    ]

    public static func isPathSafeToClean(_ rawPath: String, homeDirectory: String = NSHomeDirectory()) -> Bool {
        let normalized = URL(fileURLWithPath: rawPath).standardizedFileURL.path
        let normalizedHome = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path

        guard !normalized.isEmpty else { return false }
        guard !forbiddenExactPaths.contains(normalized) else { return false }

        // Never delete the user's home directory itself or its top-level critical folders.
        let protectedHomeRoots: Set<String> = [
            normalizedHome,
            "\(normalizedHome)/Library",
            "\(normalizedHome)/Library/Caches",
            "\(normalizedHome)/Library/Logs",
            "\(normalizedHome)/Library/Application Support",
            "\(normalizedHome)/Library/Preferences",
            "\(normalizedHome)/Library/Containers",
            "\(normalizedHome)/Desktop",
            "\(normalizedHome)/Documents",
            "\(normalizedHome)/Downloads",
            "\(normalizedHome)/Pictures",
            "\(normalizedHome)/Movies",
            "\(normalizedHome)/Music",
            "\(normalizedHome)/.Trash"
        ]
        if protectedHomeRoots.contains(normalized) {
            return false
        }

        for prefix in protectedSystemPrefixes {
            if normalized.hasPrefix(prefix) {
                return false
            }
        }

        // Prevent deleting Apple system applications inside /Applications.
        if normalized.hasPrefix("/System/Applications/") {
            return false
        }

        return true
    }

    public static func isProtectedCacheEntry(_ name: String) -> Bool {
        if protectedCacheIdentifiers.contains(name) {
            return true
        }
        return name.hasPrefix("com.apple.icloud") || name.hasPrefix("com.apple.CloudKit")
    }
}
