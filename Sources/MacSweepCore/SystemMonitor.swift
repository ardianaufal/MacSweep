import Foundation
import IOKit
import IOKit.ps
import Metal
import CMacSweepHardware

public final class SystemMonitor: @unchecked Sendable {
    private typealias CPUTicks = (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)

    private struct DiskIOCounters {
        let bytesRead: UInt64
        let bytesWritten: UInt64
        let opsRead: UInt64
        let opsWritten: UInt64
        let totalTimeNs: UInt64
        let timestamp: CFAbsoluteTime
    }

    private let lock = NSLock()
    private var previousCPUTicks: CPUTicks?
    private var previousDiskCounters: DiskIOCounters?

    private let cachedChipName: String
    private let cachedPhysicalCores: Int
    private let cachedLogicalCores: Int
    private let cachedGPUModelName: String
    private let cachedTotalRAMBytes: UInt64

    public init() {
        self.cachedChipName = Self.readSysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        self.cachedPhysicalCores = max(1, Self.readSysctlInt("hw.physicalcpu") ?? ProcessInfo.processInfo.processorCount)
        self.cachedLogicalCores = max(1, Self.readSysctlInt("hw.logicalcpu") ?? ProcessInfo.processInfo.processorCount)
        self.cachedGPUModelName = Self.detectGPUModelName()
        self.cachedTotalRAMBytes = ProcessInfo.processInfo.physicalMemory

        // Capture initial baselines so the first 1-second UI tick already computes accurate deltas.
        self.previousCPUTicks = Self.readRawCPUTicks()
        self.previousDiskCounters = Self.readRawDiskIOCounters()
    }

    public func sampleFastMetrics(smartTemperatureFallback: Double? = nil) -> SystemMetricsSnapshot {
        lock.lock()
        defer { lock.unlock() }

        let thermals = macsweep_read_thermals()
        let cpu = sampleCPU(temperatureCelsius: Self.finiteOpt(thermals.cpuCelsius))
        let gpu = sampleGPU(temperatureCelsius: Self.finiteOpt(thermals.gpuCelsius))
        let ram = sampleRAM(
            temperatureCelsius: Self.finiteOpt(thermals.ramCelsius),
            isUnifiedSoC: thermals.ramIsUnifiedSoC
        )

        let liveSSDTemp = Self.finiteOpt(thermals.ssdCelsius) ?? smartTemperatureFallback
        let ssd = sampleSSD(temperatureCelsius: liveSSDTemp)

        let thermalPressure: ThermalPressureLevel
        switch ProcessInfo.processInfo.thermalState {
        case .nominal:
            thermalPressure = .nominal
        case .fair:
            thermalPressure = .fair
        case .serious:
            thermalPressure = .serious
        case .critical:
            thermalPressure = .critical
        @unknown default:
            thermalPressure = .nominal
        }

        return SystemMetricsSnapshot(
            timestamp: Date(),
            cpu: cpu,
            gpu: gpu,
            ram: ram,
            ssd: ssd,
            thermalPressure: thermalPressure
        )
    }

    public func sampleSSDHealth() -> SSDHealthInfo {
        let smart = macsweep_read_nvme_smart()
        if smart.available {
            let modelString: String = withUnsafePointer(to: smart.modelName) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: 128) { cStr in
                    let raw = String(cString: cStr).trimmingCharacters(in: .whitespacesAndNewlines)
                    return raw.isEmpty ? "Apple NVMe SSD" : raw
                }
            }

            let healthPct = TelemetryFormatter.computeSSDHealthPercent(percentageUsed: smart.percentageUsed)
            let status: String
            if smart.criticalWarning != 0 {
                status = "Critical"
            } else if healthPct < 20 || smart.availableSpare < smart.availableSpareThreshold {
                status = "Warning"
            } else {
                status = "Verified"
            }

            let temp = Self.finiteOpt(smart.temperatureCelsius)
            let (readBytes, readOverflow) = smart.dataUnitsReadLow.multipliedReportingOverflow(by: 512_000)
            let (writeBytes, writeOverflow) = smart.dataUnitsWrittenLow.multipliedReportingOverflow(by: 512_000)

            return SSDHealthInfo(
                isAvailable: true,
                modelName: modelString,
                status: status,
                healthPercent: healthPct,
                percentageUsed: Int(smart.percentageUsed),
                availableSparePercent: Int(smart.availableSpare),
                criticalWarning: smart.criticalWarning,
                temperatureCelsius: temp,
                totalBytesRead: readOverflow ? nil : readBytes,
                totalBytesWritten: writeOverflow ? nil : writeBytes,
                powerOnHours: smart.powerOnHours,
                powerCycles: smart.powerCycles,
                mediaErrors: smart.mediaErrors,
                unsafeShutdowns: smart.unsafeShutdowns
            )
        }

        // Graceful fallback for SATA or virtualized disks exposing only "SMART Status"
        if let fallback = readBasicSMARTStatus() {
            return fallback
        }

        return .unavailable
    }

    public func sampleBatteryHealth(
        cachedProfilerHealth: (maxCapacityPercent: Double?, condition: String?)? = nil,
        thermalBatteryCelsius: Double? = nil
    ) -> BatteryHealthInfo {
        guard let matching = IOServiceMatching("AppleSmartBattery") else {
            return .unavailable
        }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != MACH_PORT_NULL else {
            return .unavailable
        }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let props = propsRef?.takeRetainedValue() as? [String: Any] else {
            return .unavailable
        }

        // On newer macOS versions some battery telemetry may live on a child AppleSmartBatteryPack entry.
        var mergedProps = props
        if let childBatteryData = readChildBatteryData(parent: service) {
            if mergedProps["BatteryData"] == nil {
                mergedProps["BatteryData"] = childBatteryData
            } else if var existing = mergedProps["BatteryData"] as? [String: Any] {
                for (k, v) in childBatteryData where existing[k] == nil {
                    existing[k] = v
                }
                mergedProps["BatteryData"] = existing
            }
        }

        let batteryData = mergedProps["BatteryData"] as? [String: Any]
        let cycleCount = Self.intValue(mergedProps["CycleCount"]) ?? Self.intValue(batteryData?["CycleCount"]) ?? 0
        let isCharging = (mergedProps["IsCharging"] as? Bool) ?? false
        let externalConnected = (mergedProps["ExternalConnected"] as? Bool) ?? false
        let fullyCharged = (mergedProps["FullyCharged"] as? Bool) ?? false

        let designCapacity = Self.intValue(mergedProps["DesignCapacity"]) ?? Self.intValue(batteryData?["DesignCapacity"])

        // Avoid Apple Silicon normalized MaxCapacity == 100!
        let fccComp1 = Self.intValue(batteryData?["FccComp1"])
        let rawMax = Self.intValue(mergedProps["AppleRawMaxCapacity"])
        let nominal = Self.intValue(mergedProps["NominalChargeCapacity"]) ?? Self.intValue(batteryData?["NominalChargeCapacity"])
        let fullCharge = Self.intValue(batteryData?["FullChargeCapacity"])
        let legacyMax = Self.intValue(mergedProps["MaxCapacity"]).flatMap { $0 > 100 ? $0 : nil }
        let maxCapacityMAh = fccComp1 ?? rawMax ?? nominal ?? fullCharge ?? legacyMax

        var chargePercent = 0
        if let maxNorm = Self.intValue(mergedProps["MaxCapacity"]), maxNorm == 100,
           let curNorm = Self.intValue(mergedProps["CurrentCapacity"]) {
            chargePercent = min(100, max(0, curNorm))
        } else if let rawCur = Self.intValue(mergedProps["AppleRawCurrentCapacity"]),
                  let maxCap = maxCapacityMAh, maxCap > 0 {
            chargePercent = min(100, max(0, Int((Double(rawCur) / Double(maxCap) * 100.0).rounded())))
        } else if let cur = Self.intValue(mergedProps["CurrentCapacity"]) {
            chargePercent = min(100, max(0, cur))
        }

        let iops = readIOPSPowerSourceFallback()
        if chargePercent == 0, let iopsCharge = iops.chargePercent {
            chargePercent = iopsCharge
        }

        let healthPercent = cachedProfilerHealth?.maxCapacityPercent
            ?? TelemetryFormatter.computeBatteryHealthPercent(maxCapacity: maxCapacityMAh, designCapacity: designCapacity)

        let condition: String
        if let profCondition = cachedProfilerHealth?.condition, !profCondition.isEmpty {
            condition = profCondition
        } else if let iopsCondition = iops.condition, !iopsCondition.isEmpty {
            condition = iopsCondition
        } else if (mergedProps["PermanentFailureStatus"] as? Int ?? 0) != 0 {
            condition = "Service Recommended"
        } else if let pct = healthPercent, pct < 80.0 {
            condition = "Service Recommended"
        } else {
            condition = "Normal"
        }

        var batteryTemp: Double? = thermalBatteryCelsius
        if batteryTemp == nil, let rawTemp = Self.intValue(mergedProps["Temperature"]) {
            let candidate: Double
            if rawTemp > 2500 {
                // Smart Battery 0.1 Kelvin (e.g. 3003 -> 27.15°C) or centi-Celsius > 25°C
                let kelvinC = Double(rawTemp) / 10.0 - 273.15
                let centiC = Double(rawTemp) / 100.0
                if kelvinC >= 5.0 && kelvinC <= 80.0 {
                    candidate = kelvinC
                } else {
                    candidate = centiC
                }
            } else {
                candidate = Double(rawTemp) / 100.0
            }
            if candidate >= 5.0 && candidate <= 85.0 {
                batteryTemp = candidate
            }
        }

        var timeRemainingMinutes: Int?
        if let tr = Self.intValue(mergedProps["TimeRemaining"]), tr > 0 && tr < 6000 {
            timeRemainingMinutes = tr
        } else if let avgEmpty = Self.intValue(mergedProps["AvgTimeToEmpty"]), !externalConnected, avgEmpty > 0 && avgEmpty < 6000 {
            timeRemainingMinutes = avgEmpty
        }

        var powerWatts: Double?
        if let voltageMV = Self.intValue(mergedProps["Voltage"]),
           let amperageMA = Self.intValue(mergedProps["InstantAmperage"]) ?? Self.intValue(mergedProps["Amperage"]) {
            let watts = (Double(voltageMV) / 1000.0) * (Double(amperageMA) / 1000.0)
            if watts.isFinite && abs(watts) <= 300.0 {
                powerWatts = watts
            }
        }

        return BatteryHealthInfo(
            isPresent: true,
            chargePercent: chargePercent,
            isCharging: isCharging,
            externalConnected: externalConnected,
            fullyCharged: fullyCharged,
            cycleCount: cycleCount,
            healthPercent: healthPercent,
            condition: condition,
            designCapacityMAh: designCapacity,
            maxCapacityMAh: maxCapacityMAh,
            temperatureCelsius: batteryTemp,
            timeRemainingMinutes: timeRemainingMinutes,
            powerWatts: powerWatts
        )
    }

    public func readBatteryThermalFallback() -> Double? {
        let thermals = macsweep_read_thermals()
        return Self.finiteOpt(thermals.batteryCelsius)
    }

    public func fetchSystemProfilerBatteryHealth() -> (maxCapacityPercent: Double?, condition: String?) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPPowerDataType", "-json"]

        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return (nil, nil)
        }

        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            return (nil, nil)
        }
        return TelemetryFormatter.parseSystemProfilerBattery(jsonData: data)
    }

    // MARK: - Private Samplers

    private func sampleCPU(temperatureCelsius: Double?) -> CPUMetrics {
        let currentTicks = Self.readRawCPUTicks()
        let breakdown: (usage: Double, user: Double, system: Double, idle: Double)
        if let prev = previousCPUTicks, let curr = currentTicks {
            breakdown = TelemetryFormatter.computeCPUUsage(previous: prev, current: curr)
        } else {
            breakdown = (0, 0, 0, 100)
        }
        if let currentTicks {
            previousCPUTicks = currentTicks
        }

        var loadAvg = [Double](repeating: 0, count: 3)
        getloadavg(&loadAvg, 3)

        return CPUMetrics(
            usagePercent: breakdown.usage,
            userPercent: breakdown.user,
            systemPercent: breakdown.system,
            idlePercent: breakdown.idle,
            temperatureCelsius: temperatureCelsius,
            physicalCores: cachedPhysicalCores,
            logicalCores: cachedLogicalCores,
            chipName: cachedChipName,
            loadAverage1m: loadAvg[0],
            loadAverage5m: loadAvg[1],
            loadAverage15m: loadAvg[2]
        )
    }

    private func sampleGPU(temperatureCelsius: Double?) -> GPUMetrics {
        var maxUtilization: Double?

        if let matching = IOServiceMatching("IOAccelerator") {
            var iterator: io_iterator_t = MACH_PORT_NULL
            if IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS {
                defer { IOObjectRelease(iterator) }
                var service = IOIteratorNext(iterator)
                while service != MACH_PORT_NULL {
                    defer {
                        IOObjectRelease(service)
                        service = IOIteratorNext(iterator)
                    }
                    var propsRef: Unmanaged<CFMutableDictionary>?
                    guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                          let props = propsRef?.takeRetainedValue() as? [String: Any],
                          let perfStats = props["PerformanceStatistics"] as? [String: Any] else {
                        continue
                    }

                    let candidateKeys = [
                        "Device Utilization %",
                        "Device Utilization",
                        "GPU Activity(%)",
                        "GPU Activity %",
                        "GPU Utilization %",
                        "GPU Core Utilization",
                        "Renderer Utilization %",
                        "Renderer Utilization"
                    ]

                    for key in candidateKeys {
                        if let val = (perfStats[key] as? NSNumber)?.doubleValue, val.isFinite {
                            let pct = min(100.0, max(0.0, val))
                            if let existing = maxUtilization {
                                maxUtilization = max(existing, pct)
                            } else {
                                maxUtilization = pct
                            }
                            break
                        }
                    }
                }
            }
        }

        return GPUMetrics(
            usagePercent: maxUtilization,
            temperatureCelsius: temperatureCelsius,
            modelName: cachedGPUModelName
        )
    }

    private func sampleRAM(temperatureCelsius: Double?, isUnifiedSoC: Bool) -> RAMMetrics {
        let host = mach_host_self()
        var pageSize: vm_size_t = 0
        host_page_size(host, &pageSize)
        let pageBytes = UInt64(pageSize > 0 ? pageSize : 4096)

        var vmStat = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vmStat) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(host, HOST_VM_INFO64, intPtr, &count)
            }
        }

        guard kr == KERN_SUCCESS else {
            return RAMMetrics(
                totalBytes: cachedTotalRAMBytes,
                usedBytes: 0,
                appBytes: 0,
                wiredBytes: 0,
                compressedBytes: 0,
                cachedBytes: 0,
                freeBytes: cachedTotalRAMBytes,
                swapUsedBytes: 0,
                swapTotalBytes: 0,
                usagePercent: 0,
                pressure: .normal,
                temperatureCelsius: temperatureCelsius,
                isUnifiedSoCTemperature: isUnifiedSoC
            )
        }

        let internalPages = UInt64(vmStat.internal_page_count)
        let purgeablePages = UInt64(vmStat.purgeable_count)
        let appPages = internalPages >= purgeablePages ? (internalPages - purgeablePages) : 0
        let appBytes = appPages * pageBytes
        let wiredBytes = UInt64(vmStat.wire_count) * pageBytes
        let compressedBytes = UInt64(vmStat.compressor_page_count) * pageBytes
        let cachedBytes = (UInt64(vmStat.external_page_count) + purgeablePages) * pageBytes
        let freeBytes = UInt64(vmStat.free_count) * pageBytes

        let usedBytes = min(cachedTotalRAMBytes, appBytes + wiredBytes + compressedBytes)
        let usagePercent = cachedTotalRAMBytes > 0
            ? min(100.0, max(0.0, Double(usedBytes) / Double(cachedTotalRAMBytes) * 100.0))
            : 0.0

        var swapUsage = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        var swapUsed: UInt64 = 0
        var swapTotal: UInt64 = 0
        if sysctlbyname("vm.swapusage", &swapUsage, &swapSize, nil, 0) == 0 {
            swapUsed = swapUsage.xsu_used
            swapTotal = swapUsage.xsu_total
        }

        let pressureLevel: MemoryPressureLevel
        if let rawPressure = Self.readSysctlInt("kern.memorystatus_vm_pressure_level") {
            switch rawPressure {
            case 4:
                pressureLevel = .critical
            case 2:
                pressureLevel = .warning
            default:
                pressureLevel = .normal
            }
        } else if usagePercent >= 90.0 {
            pressureLevel = .critical
        } else if usagePercent >= 75.0 {
            pressureLevel = .warning
        } else {
            pressureLevel = .normal
        }

        return RAMMetrics(
            totalBytes: cachedTotalRAMBytes,
            usedBytes: usedBytes,
            appBytes: appBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes,
            cachedBytes: cachedBytes,
            freeBytes: freeBytes,
            swapUsedBytes: swapUsed,
            swapTotalBytes: swapTotal,
            usagePercent: usagePercent,
            pressure: pressureLevel,
            temperatureCelsius: temperatureCelsius,
            isUnifiedSoCTemperature: isUnifiedSoC
        )
    }

    private func sampleSSD(temperatureCelsius: Double?) -> SSDMetrics {
        guard let current = Self.readRawDiskIOCounters() else {
            return SSDMetrics(
                loadPercent: 0,
                readBytesPerSecond: 0,
                writeBytesPerSecond: 0,
                readIOPS: 0,
                writeIOPS: 0,
                temperatureCelsius: temperatureCelsius
            )
        }

        defer { previousDiskCounters = current }

        guard let prev = previousDiskCounters else {
            return SSDMetrics(
                loadPercent: 0,
                readBytesPerSecond: 0,
                writeBytesPerSecond: 0,
                readIOPS: 0,
                writeIOPS: 0,
                temperatureCelsius: temperatureCelsius
            )
        }

        let elapsed = max(0.05, current.timestamp - prev.timestamp)
        let dRead = current.bytesRead >= prev.bytesRead ? current.bytesRead - prev.bytesRead : 0
        let dWrite = current.bytesWritten >= prev.bytesWritten ? current.bytesWritten - prev.bytesWritten : 0
        let dReadOps = current.opsRead >= prev.opsRead ? current.opsRead - prev.opsRead : 0
        let dWriteOps = current.opsWritten >= prev.opsWritten ? current.opsWritten - prev.opsWritten : 0
        let dTimeNs = current.totalTimeNs >= prev.totalTimeNs ? current.totalTimeNs - prev.totalTimeNs : 0

        let readPerSec = Double(dRead) / elapsed
        let writePerSec = Double(dWrite) / elapsed
        let readIOPS = Double(dReadOps) / elapsed
        let writeIOPS = Double(dWriteOps) / elapsed

        let elapsedNs = elapsed * 1_000_000_000.0
        var loadPct = elapsedNs > 0 ? (Double(dTimeNs) / elapsedNs) * 100.0 : 0.0
        if loadPct <= 0.0 && (readPerSec + writePerSec) > 0 {
            // Gentle fallback estimation if driver omits Total Time counters (e.g. against 3 GB/s nominal NVMe throughput).
            loadPct = min(100.0, ((readPerSec + writePerSec) / (3.0 * 1024.0 * 1024.0 * 1024.0)) * 100.0)
        }
        loadPct = min(100.0, max(0.0, loadPct))

        return SSDMetrics(
            loadPercent: loadPct,
            readBytesPerSecond: readPerSec,
            writeBytesPerSecond: writePerSec,
            readIOPS: readIOPS,
            writeIOPS: writeIOPS,
            temperatureCelsius: temperatureCelsius
        )
    }

    // MARK: - Helpers

    private static func readRawCPUTicks() -> CPUTicks? {
        var cpuLoad = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &cpuLoad) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return (
            user: UInt64(cpuLoad.cpu_ticks.0),
            system: UInt64(cpuLoad.cpu_ticks.1),
            idle: UInt64(cpuLoad.cpu_ticks.2),
            nice: UInt64(cpuLoad.cpu_ticks.3)
        )
    }

    private static func readRawDiskIOCounters() -> DiskIOCounters? {
        guard let matching = IOServiceMatching("IOBlockStorageDriver") else {
            return nil
        }
        var iterator: io_iterator_t = MACH_PORT_NULL
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var totalBytesRead: UInt64 = 0
        var totalBytesWritten: UInt64 = 0
        var totalOpsRead: UInt64 = 0
        var totalOpsWritten: UInt64 = 0
        var totalTimeNs: UInt64 = 0

        var service = IOIteratorNext(iterator)
        while service != MACH_PORT_NULL {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let props = propsRef?.takeRetainedValue() as? [String: Any],
                  let stats = props["Statistics"] as? [String: Any] else {
                continue
            }

            totalBytesRead &+= (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            totalBytesWritten &+= (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            totalOpsRead &+= (stats["Operations (Read)"] as? NSNumber)?.uint64Value ?? 0
            totalOpsWritten &+= (stats["Operations (Write)"] as? NSNumber)?.uint64Value ?? 0
            totalTimeNs &+= (stats["Total Time (Read)"] as? NSNumber)?.uint64Value ?? 0
            totalTimeNs &+= (stats["Total Time (Write)"] as? NSNumber)?.uint64Value ?? 0
        }

        return DiskIOCounters(
            bytesRead: totalBytesRead,
            bytesWritten: totalBytesWritten,
            opsRead: totalOpsRead,
            opsWritten: totalOpsWritten,
            totalTimeNs: totalTimeNs,
            timestamp: CFAbsoluteTimeGetCurrent()
        )
    }

    private func readBasicSMARTStatus() -> SSDHealthInfo? {
        guard let matching = IOServiceMatching("IOBlockStorageDevice") else { return nil }
        var iterator: io_iterator_t = MACH_PORT_NULL
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != MACH_PORT_NULL {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let props = propsRef?.takeRetainedValue() as? [String: Any] else {
                continue
            }

            if let smartStatus = props["SMART Status"] as? String {
                let devChars = props["Device Characteristics"] as? [String: Any]
                let model = (devChars?["Product Name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? "Internal Storage"
                return SSDHealthInfo(
                    isAvailable: true,
                    modelName: model,
                    status: smartStatus,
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
        }
        return nil
    }

    private func readChildBatteryData(parent: io_service_t) -> [String: Any]? {
        var iterator: io_iterator_t = MACH_PORT_NULL
        guard IORegistryEntryGetChildIterator(parent, kIOServicePlane, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var child = IOIteratorNext(iterator)
        while child != MACH_PORT_NULL {
            defer {
                IOObjectRelease(child)
                child = IOIteratorNext(iterator)
            }
            var propsRef: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(child, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let props = propsRef?.takeRetainedValue() as? [String: Any],
               let batteryData = props["BatteryData"] as? [String: Any] {
                return batteryData
            }
        }
        return nil
    }

    private func readIOPSPowerSourceFallback() -> (chargePercent: Int?, condition: String?) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return (nil, nil)
        }

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey] as? String
            if type == kIOPSInternalBatteryType || desc["Battery Health"] != nil {
                let cap = (desc[kIOPSCurrentCapacityKey] as? NSNumber)?.intValue
                let health = desc["Battery Health"] as? String
                return (cap, health)
            }
        }
        return (nil, nil)
    }

    private static func detectGPUModelName() -> String {
        if let metalDevice = MTLCreateSystemDefaultDevice() {
            return metalDevice.name
        }
        if let matching = IOServiceMatching("IOAccelerator") {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
            if service != MACH_PORT_NULL {
                defer { IOObjectRelease(service) }
                if let modelProp = IORegistryEntryCreateCFProperty(service, "model" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() {
                    if let str = modelProp as? String, !str.isEmpty {
                        return str
                    }
                    if let data = modelProp as? Data,
                       let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters),
                       !str.isEmpty {
                        return str
                    }
                }
            }
        }
        return "Integrated GPU"
    }

    private static func readSysctlString(_ name: String) -> String? {
        var size: size_t = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else {
            return nil
        }
        let str = String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
        return str.isEmpty ? nil : str
    }

    private static func readSysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else {
            return nil
        }
        return Int(value)
    }

    private static func intValue(_ any: Any?) -> Int? {
        if let num = any as? NSNumber {
            return num.intValue
        }
        return nil
    }

    private static func finiteOpt(_ value: Double) -> Double? {
        value.isFinite ? value : nil
    }
}
