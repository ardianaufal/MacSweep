import Foundation
import SwiftUI
import AppKit
import ServiceManagement
import MacSweepCore

enum SidebarDestination: Hashable {
    case dashboard
    case performance
    case category(CleanupCategory)
    case largeFiles
    case uninstaller
}

enum CommandQBehavior: String, CaseIterable, Identifiable {
    case ask
    case quitToMenuBar
    case quitCompletely

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ask: return "Ask each time"
        case .quitToMenuBar: return "Quit to Menu Bar"
        case .quitCompletely: return "Quit Completely"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    private static let commandQBehaviorKey = "MacSweep.commandQBehavior"
    private static let temperatureUnitKey = "MacSweep.temperatureUnit"
    private static let maxHistorySamples = 60

    @Published var selection: SidebarDestination = .dashboard
    @Published var diskUsage: DiskUsageInfo = DiskAnalyzer.currentDiskUsage()
    @Published var hasFullDiskAccess: Bool = DiskAnalyzer.hasFullDiskAccess()

    @Published var metrics: SystemMetricsSnapshot = .empty
    @Published var ssdHealth: SSDHealthInfo = .unavailable
    @Published var batteryHealth: BatteryHealthInfo = .unavailable
    @Published var cpuHistory: [Double] = []
    @Published var gpuHistory: [Double] = []
    @Published var ramHistory: [Double] = []
    @Published var ssdHistory: [Double] = []
    @Published var isPopoverVisible: Bool = false
    @Published var isRefreshingHealth: Bool = false
    @Published var temperatureUnit: TemperatureUnit = .celsius

    @Published var itemsByCategory: [CleanupCategory: [ScanItem]] = [:]
    @Published var largeFiles: [LargeFileItem] = []
    @Published var installedApps: [InstalledAppInfo] = []

    @Published var isScanning: Bool = false
    @Published var scanStatusText: String = ""
    @Published var scanProgress: Double = 0
    @Published var hasCompletedSmartScan: Bool = false

    @Published var isScanningLargeFiles: Bool = false
    @Published var hasScannedLargeFiles: Bool = false
    @Published var largeFileMinMB: Int = 100

    @Published var isScanningApps: Bool = false
    @Published var hasScannedApps: Bool = false

    @Published var isCleaning: Bool = false
    @Published var cleanStatusText: String = ""
    @Published var cleanProgress: Double = 0

    @Published var isDryRun: Bool = false
    @Published var moveToTrash: Bool = true
    @Published var searchQuery: String = ""

    @Published var launchAtLogin: Bool = false
    @Published var loginItemError: String?
    @Published var commandQBehavior: CommandQBehavior = .ask

    @Published var lastCleanSummary: CleanSummary?
    @Published var showCleanResultSheet: Bool = false
    @Published var showConfirmCleanAlert: Bool = false
    @Published var pendingCleanAction: (() -> Void)?
    @Published var pendingCleanMessage: String = ""

    weak var appDelegate: AppDelegate?

    private let scanner = JunkScanner()
    private let uninstaller = AppUninstaller()
    private let cleaner = CleanerEngine()
    private let systemMonitor = SystemMonitor()
    private let telemetryQueue = DispatchQueue(label: "com.ardianaufal.MacSweep.telemetry", qos: .utility)

    private var diskMonitorTask: Task<Void, Never>?
    private var activeObserver: NSObjectProtocol?
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var isScreenAsleep: Bool = false

    private var isTelemetrySampleInFlight: Bool = false
    private var isHealthRefreshInFlight: Bool = false
    private var cachedProfilerBatteryHealth: (maxCapacityPercent: Double?, condition: String?) = (nil, nil)
    private var lastSSDHealthCheck: Date = .distantPast
    private var lastProfilerHealthCheck: Date = .distantPast

    var menuBarFreeSpaceText: String {
        ByteFormatter.format(diskUsage.availableBytes)
    }

    init() {
        if let saved = UserDefaults.standard.string(forKey: Self.commandQBehaviorKey),
           let behavior = CommandQBehavior(rawValue: saved) {
            self.commandQBehavior = behavior
        }
        if let savedUnit = UserDefaults.standard.string(forKey: Self.temperatureUnitKey),
           let unit = TemperatureUnit(rawValue: savedUnit) {
            self.temperatureUnit = unit
        }
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        startLiveMonitors()
        refreshHardwareHealth()
        refreshTelemetryNow()
    }

    func setTemperatureUnit(_ unit: TemperatureUnit) {
        temperatureUnit = unit
        UserDefaults.standard.set(unit.rawValue, forKey: Self.temperatureUnitKey)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        loginItemError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            loginItemError = "Could not update Login Items: \(error.localizedDescription)"
        }
    }

    func setCommandQBehavior(_ behavior: CommandQBehavior) {
        commandQBehavior = behavior
        UserDefaults.standard.set(behavior.rawValue, forKey: Self.commandQBehaviorKey)
    }

    func handleCommandQ() {
        switch commandQBehavior {
        case .quitToMenuBar:
            quitToMenuBar()
        case .quitCompletely:
            quitCompletely()
        case .ask:
            showQuitOptionsDialog()
        }
    }

    func quitToMenuBar() {
        for window in NSApp.windows where window.isVisible && window.canBecomeMain {
            window.close()
        }
        NSApp.setActivationPolicy(.accessory)
    }

    func quitCompletely() {
        appDelegate?.allowCompleteTermination = true
        NSApp.terminate(nil)
    }

    private func showQuitOptionsDialog() {
        let alert = NSAlert()
        alert.messageText = "Quit MacSweep?"
        alert.informativeText = "Keep MacSweep running in your menu bar to show live free space, or quit completely?"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Quit to Menu Bar")
        alert.addButton(withTitle: "Quit Completely")
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Remember my choice"

        let response = alert.runModal()
        let remember = alert.suppressionButton?.state == .on

        switch response {
        case .alertFirstButtonReturn:
            if remember { setCommandQBehavior(.quitToMenuBar) }
            quitToMenuBar()
        case .alertSecondButtonReturn:
            if remember { setCommandQBehavior(.quitCompletely) }
            quitCompletely()
        default:
            break
        }
    }

    deinit {
        diskMonitorTask?.cancel()
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }

    private func startLiveMonitors() {
        // Refresh immediately whenever the user switches back to MacSweep.
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshDiskUsageOnly()
                self?.refreshTelemetryNow()
            }
        }

        // Pause polling while the display is asleep to save battery.
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isScreenAsleep = true
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isScreenAsleep = false
                self?.refreshDiskUsageOnly()
                self?.refreshTelemetryNow()
            }
        }

        // Lightweight 1-second loop: always keeps menu bar free space updated while awake,
        // and samples CPU/GPU/RAM/SSD telemetry whenever the main window or menu bar popover is visible.
        diskMonitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { break }
                guard let self else { break }
                if !self.isScreenAsleep {
                    self.refreshDiskUsageOnly()
                    if self.shouldSampleTelemetry {
                        self.sampleTelemetryTick()
                    }
                }
            }
        }
    }

    private var shouldSampleTelemetry: Bool {
        if isPopoverVisible {
            return true
        }
        return NSApp.windows.contains { $0.isVisible && $0.canBecomeMain && !$0.isMiniaturized }
    }

    func refreshTelemetryNow() {
        sampleTelemetryTick()
    }

    func refreshHardwareHealth() {
        guard !isHealthRefreshInFlight else { return }
        isHealthRefreshInFlight = true
        isRefreshingHealth = true

        let monitor = systemMonitor
        telemetryQueue.async { [weak self] in
            let smart = monitor.sampleSSDHealth()
            let profiler = monitor.fetchSystemProfilerBatteryHealth()
            let thermalBatt = monitor.readBatteryThermalFallback()
            let battery = monitor.sampleBatteryHealth(
                cachedProfilerHealth: profiler,
                thermalBatteryCelsius: thermalBatt
            )

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.ssdHealth = smart
                self.cachedProfilerBatteryHealth = profiler
                self.batteryHealth = battery
                self.lastSSDHealthCheck = Date()
                self.lastProfilerHealthCheck = Date()
                self.isHealthRefreshInFlight = false
                self.isRefreshingHealth = false
            }
        }
    }

    private func sampleTelemetryTick() {
        guard !isTelemetrySampleInFlight else { return }
        isTelemetrySampleInFlight = true

        let monitor = systemMonitor
        let smartTempFallback = ssdHealth.temperatureCelsius
        let profilerCache = cachedProfilerBatteryHealth
        let shouldRefreshSSDHealth = Date().timeIntervalSince(lastSSDHealthCheck) >= 60.0
        let shouldRefreshProfiler = Date().timeIntervalSince(lastProfilerHealthCheck) >= 900.0

        telemetryQueue.async { [weak self] in
            let snapshot = monitor.sampleFastMetrics(smartTemperatureFallback: smartTempFallback)
            let updatedSSDHealth = shouldRefreshSSDHealth ? monitor.sampleSSDHealth() : nil
            let updatedProfiler = shouldRefreshProfiler ? monitor.fetchSystemProfilerBatteryHealth() : nil
            let activeProfiler = updatedProfiler ?? profilerCache
            let thermalBatt = monitor.readBatteryThermalFallback()
            let updatedBattery = monitor.sampleBatteryHealth(
                cachedProfilerHealth: activeProfiler,
                thermalBatteryCelsius: thermalBatt
            )

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.metrics = snapshot
                self.batteryHealth = updatedBattery
                if let updatedSSDHealth {
                    self.ssdHealth = updatedSSDHealth
                    self.lastSSDHealthCheck = Date()
                }
                if let updatedProfiler {
                    self.cachedProfilerBatteryHealth = updatedProfiler
                    self.lastProfilerHealthCheck = Date()
                }

                self.appendHistory(&self.cpuHistory, value: snapshot.cpu.usagePercent)
                self.appendHistory(&self.gpuHistory, value: snapshot.gpu.usagePercent ?? 0)
                self.appendHistory(&self.ramHistory, value: snapshot.ram.usagePercent)
                self.appendHistory(&self.ssdHistory, value: snapshot.ssd.loadPercent)

                self.isTelemetrySampleInFlight = false
            }
        }
    }

    private func appendHistory(_ array: inout [Double], value: Double) {
        let clamped = min(100.0, max(0.0, value.isFinite ? value : 0.0))
        array.append(clamped)
        if array.count > Self.maxHistorySamples {
            array.removeFirst(array.count - Self.maxHistorySamples)
        }
    }

    private func refreshDiskUsageOnly() {
        let updated = DiskAnalyzer.currentDiskUsage()
        if updated != diskUsage {
            diskUsage = updated
        }
    }

    var totalScannableBytes: Int64 {
        itemsByCategory.values.flatMap { $0 }.reduce(0) { $0 + $1.size }
    }

    var totalSelectedBytes: Int64 {
        itemsByCategory.values.flatMap { $0 }.filter(\.isSelected).reduce(0) { $0 + $1.size }
    }

    var totalSelectedCount: Int {
        itemsByCategory.values.flatMap { $0 }.filter(\.isSelected).count
    }

    func totalBytes(for category: CleanupCategory) -> Int64 {
        (itemsByCategory[category] ?? []).reduce(0) { $0 + $1.size }
    }

    func selectedBytes(for category: CleanupCategory) -> Int64 {
        (itemsByCategory[category] ?? []).filter(\.isSelected).reduce(0) { $0 + $1.size }
    }

    func refreshDiskStatus() {
        diskUsage = DiskAnalyzer.currentDiskUsage()
        hasFullDiskAccess = DiskAnalyzer.hasFullDiskAccess()
    }

    func runSmartScan(thenPromptClean: Bool = false) {
        guard !isScanning && !isCleaning else { return }
        isScanning = true
        scanProgress = 0
        scanStatusText = "Preparing Smart Scan…"

        let scannerRef = scanner
        Task.detached(priority: .userInitiated) {
            let results = scannerRef.scanAllCategories { category, index, total in
                Task { @MainActor in
                    self.scanStatusText = "Scanning \(category.rawValue)…"
                    self.scanProgress = Double(index) / Double(max(total, 1))
                }
            }
            let updatedDisk = DiskAnalyzer.currentDiskUsage()
            let fda = DiskAnalyzer.hasFullDiskAccess()

            await MainActor.run {
                self.itemsByCategory = results
                self.diskUsage = updatedDisk
                self.hasFullDiskAccess = fda
                self.scanProgress = 1.0
                self.scanStatusText = "Scan complete"
                self.hasCompletedSmartScan = true
                self.isScanning = false

                if thenPromptClean && self.totalSelectedCount > 0 {
                    self.requestCleanSelectedJunk()
                }
            }
        }
    }

    func scanLargeFiles() {
        guard !isScanningLargeFiles && !isCleaning else { return }
        isScanningLargeFiles = true
        let minBytes = Int64(largeFileMinMB) * 1024 * 1024
        let scannerRef = scanner

        Task.detached(priority: .userInitiated) {
            let found = scannerRef.scanLargeFiles(minBytes: minBytes)
            await MainActor.run {
                self.largeFiles = found
                self.hasScannedLargeFiles = true
                self.isScanningLargeFiles = false
            }
        }
    }

    func scanInstalledApps() {
        guard !isScanningApps && !isCleaning else { return }
        isScanningApps = true
        let uninstallerRef = uninstaller

        Task.detached(priority: .userInitiated) {
            let found = uninstallerRef.scanInstalledApps()
            await MainActor.run {
                self.installedApps = found
                self.hasScannedApps = true
                self.isScanningApps = false
            }
        }
    }

    func toggleItem(_ item: ScanItem) {
        guard var list = itemsByCategory[item.category],
              let idx = list.firstIndex(where: { $0.id == item.id }) else { return }
        list[idx].isSelected.toggle()
        itemsByCategory[item.category] = list
    }

    func setAllSelected(_ selected: Bool, in category: CleanupCategory) {
        guard var list = itemsByCategory[category] else { return }
        for idx in list.indices {
            list[idx].isSelected = selected
        }
        itemsByCategory[category] = list
    }

    func toggleLargeFile(_ file: LargeFileItem) {
        guard let idx = largeFiles.firstIndex(where: { $0.id == file.id }) else { return }
        largeFiles[idx].isSelected.toggle()
    }

    func toggleAppLeftover(appId: UUID, leftoverId: UUID) {
        guard let appIdx = installedApps.firstIndex(where: { $0.id == appId }),
              let leftIdx = installedApps[appIdx].leftovers.firstIndex(where: { $0.id == leftoverId }) else { return }
        installedApps[appIdx].leftovers[leftIdx].isSelected.toggle()
    }

    func runningAdobeApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { app in
            guard !app.isTerminated, app.activationPolicy == .regular else { return false }
            let bundleId = app.bundleIdentifier?.lowercased() ?? ""
            let name = app.localizedName?.lowercased() ?? ""
            return bundleId.hasPrefix("com.adobe.")
                || name.hasPrefix("adobe ")
                || name.contains("photoshop")
                || name.contains("illustrator")
                || name.contains("premiere")
                || name.contains("after effects")
                || name.contains("lightroom")
                || name.contains("indesign")
                || name.contains("media encoder")
        }
    }

    func requestCleanSelectedJunk(category: CleanupCategory? = nil) {
        let targets: [ScanItem]
        if let category {
            targets = (itemsByCategory[category] ?? []).filter(\.isSelected)
        } else {
            targets = itemsByCategory.values.flatMap { $0 }.filter(\.isSelected)
        }
        guard !targets.isEmpty else { return }

        let includesAdobe = targets.contains { $0.category == .adobeCaches }
        if includesAdobe && !isDryRun {
            let openAdobe = runningAdobeApps()
            if !openAdobe.isEmpty {
                promptCloseAdobeApps(openAdobe, targets: targets)
                return
            }
        }

        presentCleanConfirmation(for: targets)
    }

    private func promptCloseAdobeApps(_ openApps: [NSRunningApplication], targets: [ScanItem]) {
        let appNames = openApps.compactMap(\.localizedName).joined(separator: ", ")
        let hasNonAdobeTargets = targets.contains { $0.category != .adobeCaches }

        let alert = NSAlert()
        alert.messageText = "Close Adobe Apps Before Cleaning?"
        alert.informativeText = "\(appNames.isEmpty ? "An Adobe app is" : "\(appNames) is") currently open. Please close Adobe apps first so MacSweep can safely delete their cache and temporary files without affecting unsaved work."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Close Adobe Apps & Continue")
        if hasNonAdobeTargets {
            alert.addButton(withTitle: "Skip Adobe Items")
        }
        alert.addButton(withTitle: "Cancel")

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            for app in openApps {
                app.terminate()
            }
            Task { @MainActor in
                // Wait up to 3 seconds for Adobe apps to quit cleanly (e.g. save prompts).
                for _ in 0..<12 {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    if self.runningAdobeApps().isEmpty {
                        break
                    }
                }
                let stillOpen = self.runningAdobeApps()
                if stillOpen.isEmpty {
                    self.presentCleanConfirmation(for: targets)
                } else {
                    let stillNames = stillOpen.compactMap(\.localizedName).joined(separator: ", ")
                    let notice = NSAlert()
                    notice.messageText = "Adobe Apps Still Open"
                    notice.informativeText = "\(stillNames.isEmpty ? "An Adobe app" : stillNames) did not close yet (it may have unsaved documents). Close it first and try again."
                    notice.alertStyle = .informational
                    notice.addButton(withTitle: "OK")
                    notice.runModal()
                }
            }
        } else if hasNonAdobeTargets && response == .alertSecondButtonReturn {
            let nonAdobe = targets.filter { $0.category != .adobeCaches }
            if !nonAdobe.isEmpty {
                presentCleanConfirmation(for: nonAdobe)
            }
        }
    }

    private func presentCleanConfirmation(for targets: [ScanItem]) {
        let totalSize = targets.reduce(0) { $0 + $1.size }
        let modeLabel = isDryRun
            ? "simulate cleaning (Dry-Run)"
            : (moveToTrash ? "move to Trash" : "permanently delete")

        pendingCleanMessage = "MacSweep will \(modeLabel) \(targets.count) item(s) totaling \(ByteFormatter.format(totalSize))."
        pendingCleanAction = { [weak self] in
            self?.executeClean(
                entries: targets.map { ($0.path, $0.size) },
                onComplete: { cleanedPaths in
                    guard let self else { return }
                    if !self.isDryRun {
                        for cat in CleanupCategory.allCases {
                            if let items = self.itemsByCategory[cat] {
                                self.itemsByCategory[cat] = items.filter { !cleanedPaths.contains($0.path) }
                            }
                        }
                    }
                }
            )
        }
        showConfirmCleanAlert = true
    }

    func requestCleanSelectedLargeFiles() {
        let targets = largeFiles.filter(\.isSelected)
        guard !targets.isEmpty else { return }
        let totalSize = targets.reduce(0) { $0 + $1.size }
        let modeLabel = isDryRun
            ? "simulate removing (Dry-Run)"
            : (moveToTrash ? "move to Trash" : "permanently delete")

        pendingCleanMessage = "MacSweep will \(modeLabel) \(targets.count) large file(s) totaling \(ByteFormatter.format(totalSize))."
        pendingCleanAction = { [weak self] in
            self?.executeClean(
                entries: targets.map { ($0.path, $0.size) },
                onComplete: { cleanedPaths in
                    guard let self else { return }
                    if !self.isDryRun {
                        self.largeFiles.removeAll { cleanedPaths.contains($0.path) }
                    }
                }
            )
        }
        showConfirmCleanAlert = true
    }

    func requestUninstallApp(_ app: InstalledAppInfo) {
        let selectedLeftovers = app.leftovers.filter(\.isSelected)
        var entries: [(String, Int64)] = [(app.path, app.appSize)]
        entries.append(contentsOf: selectedLeftovers.map { ($0.path, $0.size) })
        let totalSize = entries.reduce(0) { $0 + $1.1 }
        let modeLabel = isDryRun ? "simulate uninstalling (Dry-Run)" : "move to Trash"

        pendingCleanMessage = "MacSweep will \(modeLabel) \"\(app.name)\" and \(selectedLeftovers.count) associated leftover item(s) totaling \(ByteFormatter.format(totalSize))."
        pendingCleanAction = { [weak self] in
            self?.executeClean(
                entries: entries,
                forceTrash: true,
                onComplete: { cleanedPaths in
                    guard let self else { return }
                    if !self.isDryRun && cleanedPaths.contains(app.path) {
                        self.installedApps.removeAll { $0.id == app.id }
                    }
                }
            )
        }
        showConfirmCleanAlert = true
    }

    private func executeClean(
        entries: [(String, Int64)],
        forceTrash: Bool = false,
        onComplete: @escaping (Set<String>) -> Void
    ) {
        guard !isCleaning else { return }
        isCleaning = true
        cleanProgress = 0
        cleanStatusText = isDryRun ? "Running Dry-Run simulation…" : "Cleaning selected items…"

        let cleanerRef = cleaner
        let dryRun = isDryRun
        let useTrash = forceTrash || moveToTrash

        Task.detached(priority: .userInitiated) {
            let summary = cleanerRef.clean(
                paths: entries,
                dryRun: dryRun,
                moveToTrash: useTrash
            ) { current, total, path in
                Task { @MainActor in
                    self.cleanProgress = Double(current) / Double(max(total, 1))
                    self.cleanStatusText = URL(fileURLWithPath: path).lastPathComponent
                }
            }

            let failedPaths = Set(summary.failures.map(\.path))
            let cleanedPaths = Set(entries.map(\.0)).subtracting(failedPaths)
            let updatedDisk = DiskAnalyzer.currentDiskUsage()

            await MainActor.run {
                onComplete(cleanedPaths)
                self.diskUsage = updatedDisk
                self.lastCleanSummary = summary
                self.isCleaning = false
                self.showCleanResultSheet = true
            }
        }
    }

    func revealInFinder(path: String) {
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}
