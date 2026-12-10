#ifndef CMACSWEEP_HARDWARE_H
#define CMACSWEEP_HARDWARE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    double cpuCelsius;
    double gpuCelsius;
    double ramCelsius;
    bool ramIsUnifiedSoC;
    double ssdCelsius;
    double batteryCelsius;
    int32_t sensorCount;
} MacSweepThermalSnapshot;

typedef struct {
    bool available;
    uint8_t criticalWarning;
    uint8_t percentageUsed;
    uint8_t availableSpare;
    uint8_t availableSpareThreshold;
    double temperatureCelsius;
    uint64_t dataUnitsReadLow;
    uint64_t dataUnitsWrittenLow;
    uint64_t powerCycles;
    uint64_t powerOnHours;
    uint64_t unsafeShutdowns;
    uint64_t mediaErrors;
    char modelName[128];
} MacSweepNVMeSMARTInfo;

MacSweepThermalSnapshot macsweep_read_thermals(void);
MacSweepNVMeSMARTInfo macsweep_read_nvme_smart(void);

#ifdef __cplusplus
}
#endif

#endif /* CMACSWEEP_HARDWARE_H */
