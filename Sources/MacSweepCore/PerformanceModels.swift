import Foundation

public enum TemperatureUnit: String, CaseIterable, Identifiable, Codable, Sendable {
    case celsius = "°C"
    case fahrenheit = "°F"

    public var id: String { rawValue }

    public func convert(_ celsius: Double) -> Double {
        switch self {
        case .celsius:
            return celsius
        case .fahrenheit:
            return (celsius * 9.0 / 5.0) + 32.0
        }
    }

    public func format(_ celsius: Double?) -> String {
        guard let celsius, celsius.isFinite else {
            return "—"
        }
        return String(format: "%.0f%@", convert(celsius), rawValue)
    }
}

public enum ThermalPressureLevel: String, Sendable, Equatable {
    case nominal = "Nominal"
    case fair = "Fair"
    case serious = "Serious"
    case critical = "Critical"
}

public enum MemoryPressureLevel: String, Sendable, Equatable {
    case normal = "Normal"
    case warning = "Warning"
    case critical = "Critical"
}

public struct CPUMetrics: Equatable, Sendable {
    public let usagePercent: Double
    public let userPercent: Double
    public let systemPercent: Double
    public let idlePercent: Double
    public let temperatureCelsius: Double?
    public let physicalCores: Int
    public let logicalCores: Int
    public let chipName: String
    public let loadAverage1m: Double
    public let loadAverage5m: Double
    public let loadAverage15m: Double

    public init(
        usagePercent: Double,
        userPercent: Double,
        systemPercent: Double,
        idlePercent: Double,
        temperatureCelsius: Double?,
        physicalCores: Int,
        logicalCores: Int,
        chipName: String,
        loadAverage1m: Double,
        loadAverage5m: Double,
        loadAverage15m: Double
    ) {
        self.usagePercent = usagePercent
        self.userPercent = userPercent
        self.systemPercent = systemPercent
        self.idlePercent = idlePercent
        self.temperatureCelsius = temperatureCelsius
        self.physicalCores = physicalCores
        self.logicalCores = logicalCores
        self.chipName = chipName
        self.loadAverage1m = loadAverage1m
        self.loadAverage5m = loadAverage5m
        self.loadAverage15m = loadAverage15m
    }

    public static let empty = CPUMetrics(
        usagePercent: 0,
        userPercent: 0,
        systemPercent: 0,
        idlePercent: 100,
        temperatureCelsius: nil,
        physicalCores: 0,
        logicalCores: 0,
        chipName: "Mac CPU",
        loadAverage1m: 0,
        loadAverage5m: 0,
        loadAverage15m: 0
    )
}

public struct GPUMetrics: Equatable, Sendable {
    public let usagePercent: Double?
    public let temperatureCelsius: Double?
    public let modelName: String

    public init(usagePercent: Double?, temperatureCelsius: Double?, modelName: String) {
        self.usagePercent = usagePercent
        self.temperatureCelsius = temperatureCelsius
        self.modelName = modelName
    }

    public static let empty = GPUMetrics(usagePercent: nil, temperatureCelsius: nil, modelName: "Apple GPU")
}

public struct RAMMetrics: Equatable, Sendable {
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let appBytes: UInt64
    public let wiredBytes: UInt64
    public let compressedBytes: UInt64
    public let cachedBytes: UInt64
    public let freeBytes: UInt64
    public let swapUsedBytes: UInt64
    public let swapTotalBytes: UInt64
    public let usagePercent: Double
    public let pressure: MemoryPressureLevel
    public let temperatureCelsius: Double?
    public let isUnifiedSoCTemperature: Bool

    public init(
        totalBytes: UInt64,
        usedBytes: UInt64,
        appBytes: UInt64,
        wiredBytes: UInt64,
        compressedBytes: UInt64,
        cachedBytes: UInt64,
        freeBytes: UInt64,
        swapUsedBytes: UInt64,
        swapTotalBytes: UInt64,
        usagePercent: Double,
        pressure: MemoryPressureLevel,
        temperatureCelsius: Double?,
        isUnifiedSoCTemperature: Bool
    ) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.appBytes = appBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.cachedBytes = cachedBytes
        self.freeBytes = freeBytes
        self.swapUsedBytes = swapUsedBytes
        self.swapTotalBytes = swapTotalBytes
        self.usagePercent = usagePercent
        self.pressure = pressure
        self.temperatureCelsius = temperatureCelsius
        self.isUnifiedSoCTemperature = isUnifiedSoCTemperature
    }

    public static let empty = RAMMetrics(
        totalBytes: 0,
        usedBytes: 0,
        appBytes: 0,
        wiredBytes: 0,
        compressedBytes: 0,
        cachedBytes: 0,
        freeBytes: 0,
        swapUsedBytes: 0,
        swapTotalBytes: 0,
        usagePercent: 0,
        pressure: .normal,
        temperatureCelsius: nil,
        isUnifiedSoCTemperature: false
    )
}

public struct SSDMetrics: Equatable, Sendable {
    public let loadPercent: Double
    public let readBytesPerSecond: Double
    public let writeBytesPerSecond: Double
    public let readIOPS: Double
    public let writeIOPS: Double
    public let temperatureCelsius: Double?

    public init(
        loadPercent: Double,
        readBytesPerSecond: Double,
        writeBytesPerSecond: Double,
        readIOPS: Double,
        writeIOPS: Double,
        temperatureCelsius: Double?
    ) {
        self.loadPercent = loadPercent
        self.readBytesPerSecond = readBytesPerSecond
        self.writeBytesPerSecond = writeBytesPerSecond
        self.readIOPS = readIOPS
        self.writeIOPS = writeIOPS
        self.temperatureCelsius = temperatureCelsius
    }

    public static let empty = SSDMetrics(
        loadPercent: 0,
        readBytesPerSecond: 0,
        writeBytesPerSecond: 0,
        readIOPS: 0,
        writeIOPS: 0,
        temperatureCelsius: nil
    )
}

public struct SSDHealthInfo: Equatable, Sendable {
    public let isAvailable: Bool
    public let modelName: String
    public let status: String
    public let healthPercent: Int?
    public let percentageUsed: Int?
    public let availableSparePercent: Int?
    public let criticalWarning: UInt8
    public let temperatureCelsius: Double?
    public let totalBytesRead: UInt64?
    public let totalBytesWritten: UInt64?
    public let powerOnHours: UInt64?
    public let powerCycles: UInt64?
    public let mediaErrors: UInt64?
    public let unsafeShutdowns: UInt64?

    public init(
        isAvailable: Bool,
        modelName: String,
        status: String,
        healthPercent: Int?,
        percentageUsed: Int?,
        availableSparePercent: Int?,
        criticalWarning: UInt8,
        temperatureCelsius: Double?,
        totalBytesRead: UInt64?,
        totalBytesWritten: UInt64?,
        powerOnHours: UInt64?,
        powerCycles: UInt64?,
        mediaErrors: UInt64?,
        unsafeShutdowns: UInt64?
    ) {
        self.isAvailable = isAvailable
        self.modelName = modelName
        self.status = status
        self.healthPercent = healthPercent
        self.percentageUsed = percentageUsed
        self.availableSparePercent = availableSparePercent
        self.criticalWarning = criticalWarning
        self.temperatureCelsius = temperatureCelsius
        self.totalBytesRead = totalBytesRead
        self.totalBytesWritten = totalBytesWritten
        self.powerOnHours = powerOnHours
        self.powerCycles = powerCycles
        self.mediaErrors = mediaErrors
        self.unsafeShutdowns = unsafeShutdowns
    }

    public static let unavailable = SSDHealthInfo(
        isAvailable: false,
        modelName: "Internal SSD",
        status: "Unavailable",
        healthPercent: nil,
        percentageUsed: nil,
        availableSparePercent: nil,
        criticalWarning: 0,
        temperatureCelsius: nil,
        totalBytesRead: nil,
        totalBytesWritten: nil,
        powerOnHours: nil,
        powerCycles: nil,
        mediaErrors: nil,
        unsafeShutdowns: nil
    )
}

public struct BatteryHealthInfo: Equatable, Sendable {
    public let isPresent: Bool
    public let chargePercent: Int
    public let isCharging: Bool
    public let externalConnected: Bool
    public let fullyCharged: Bool
    public let cycleCount: Int
    public let healthPercent: Double?
    public let condition: String
    public let designCapacityMAh: Int?
    public let maxCapacityMAh: Int?
    public let temperatureCelsius: Double?
    public let timeRemainingMinutes: Int?
    public let powerWatts: Double?

    public init(
        isPresent: Bool,
        chargePercent: Int,
        isCharging: Bool,
        externalConnected: Bool,
        fullyCharged: Bool,
        cycleCount: Int,
        healthPercent: Double?,
        condition: String,
        designCapacityMAh: Int?,
        maxCapacityMAh: Int?,
        temperatureCelsius: Double?,
        timeRemainingMinutes: Int?,
        powerWatts: Double?
    ) {
        self.isPresent = isPresent
        self.chargePercent = chargePercent
        self.isCharging = isCharging
        self.externalConnected = externalConnected
        self.fullyCharged = fullyCharged
        self.cycleCount = cycleCount
        self.healthPercent = healthPercent
        self.condition = condition
        self.designCapacityMAh = designCapacityMAh
        self.maxCapacityMAh = maxCapacityMAh
        self.temperatureCelsius = temperatureCelsius
        self.timeRemainingMinutes = timeRemainingMinutes
        self.powerWatts = powerWatts
    }

    public static let unavailable = BatteryHealthInfo(
        isPresent: false,
        chargePercent: 0,
        isCharging: false,
        externalConnected: true,
        fullyCharged: false,
        cycleCount: 0,
        healthPercent: nil,
        condition: "Not Installed",
        designCapacityMAh: nil,
        maxCapacityMAh: nil,
        temperatureCelsius: nil,
        timeRemainingMinutes: nil,
        powerWatts: nil
    )
}

public struct SystemMetricsSnapshot: Equatable, Sendable {
    public let timestamp: Date
    public let cpu: CPUMetrics
    public let gpu: GPUMetrics
    public let ram: RAMMetrics
    public let ssd: SSDMetrics
    public let thermalPressure: ThermalPressureLevel

    public init(
        timestamp: Date,
        cpu: CPUMetrics,
        gpu: GPUMetrics,
        ram: RAMMetrics,
        ssd: SSDMetrics,
        thermalPressure: ThermalPressureLevel
    ) {
        self.timestamp = timestamp
        self.cpu = cpu
        self.gpu = gpu
        self.ram = ram
        self.ssd = ssd
        self.thermalPressure = thermalPressure
    }

    public static let empty = SystemMetricsSnapshot(
        timestamp: Date(),
        cpu: .empty,
        gpu: .empty,
        ram: .empty,
        ssd: .empty,
        thermalPressure: .nominal
    )
}

public enum TelemetryFormatter {
    public static func throughput(_ bytesPerSec: Double) -> String {
        let clamped = max(0, bytesPerSec.isFinite ? bytesPerSec : 0)
        if clamped < 1024 {
            return String(format: "%.0f B/s", clamped)
        }
        let kb = clamped / 1024.0
        if kb < 1024 {
            return String(format: "%.0f KB/s", kb)
        }
        let mb = kb / 1024.0
        if mb < 1024 {
            return String(format: "%.1f MB/s", mb)
        }
        let gb = mb / 1024.0
        return String(format: "%.2f GB/s", gb)
    }

    public static func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(min(bytes, UInt64(Int64.max))), countStyle: .memory)
    }

    public static func formatStorageBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(min(bytes, UInt64(Int64.max))), countStyle: .file)
    }

    public static func computeCPUUsage(
        previous: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64),
        current: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)
    ) -> (usage: Double, user: Double, system: Double, idle: Double) {
        let dUser = current.user >= previous.user ? current.user - previous.user : 0
        let dSystem = current.system >= previous.system ? current.system - previous.system : 0
        let dIdle = current.idle >= previous.idle ? current.idle - previous.idle : 0
        let dNice = current.nice >= previous.nice ? current.nice - previous.nice : 0

        let total = dUser + dSystem + dIdle + dNice
        guard total > 0 else {
            return (0, 0, 0, 100)
        }

        let userPct = min(100, max(0, Double(dUser + dNice) / Double(total) * 100.0))
        let sysPct = min(100, max(0, Double(dSystem) / Double(total) * 100.0))
        let idlePct = min(100, max(0, Double(dIdle) / Double(total) * 100.0))
        let activePct = min(100, max(0, userPct + sysPct))
        return (activePct, userPct, sysPct, idlePct)
    }

    public static func computeSSDHealthPercent(percentageUsed: UInt8) -> Int {
        max(0, 100 - Int(percentageUsed))
    }

    public static func computeBatteryHealthPercent(maxCapacity: Int?, designCapacity: Int?) -> Double? {
        guard let maxCap = maxCapacity, let designCap = designCapacity,
              maxCap > 100, designCap > 100 else {
            return nil
        }
        return min(100.0, max(0.0, Double(maxCap) / Double(designCap) * 100.0))
    }

    public static func parseSystemProfilerBattery(jsonData: Data) -> (maxCapacityPercent: Double?, condition: String?) {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let entries = root["SPPowerDataType"] as? [[String: Any]] else {
            return (nil, nil)
        }

        for entry in entries {
            if let healthInfo = entry["sppower_battery_health_info"] as? [String: Any] {
                var maxCapPct: Double?
                if let maxCapStr = healthInfo["sppower_battery_health_maximum_capacity"] as? String {
                    let cleaned = maxCapStr.replacingOccurrences(of: "%", with: "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    maxCapPct = Double(cleaned)
                } else if let maxCapNum = healthInfo["sppower_battery_health_maximum_capacity"] as? NSNumber {
                    maxCapPct = maxCapNum.doubleValue
                }

                let condition = healthInfo["sppower_battery_health"] as? String
                if maxCapPct != nil || condition != nil {
                    return (maxCapPct, condition)
                }
            }
        }

        return (nil, nil)
    }
}
