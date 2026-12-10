#include "CMacSweepHardware.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/IOKitKeys.h>
#include <IOKit/IOKitLib.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#if __has_include(<IOKit/storage/NVMe/NVMeSMARTLibExternal.h>)
#include <IOKit/storage/NVMe/NVMeSMARTLibExternal.h>
#define MACSWEEP_HAS_NVME_HEADER 1
#else
#define MACSWEEP_HAS_NVME_HEADER 0
#endif

/* ============================================================================
 * 1. Read-Only AppleSMC Thermal Sensor Reader (Apple Silicon flt + Intel sp78)
 * ============================================================================ */

#define MACSWEEP_KERNEL_INDEX_SMC 2
#define MACSWEEP_SMC_CMD_READ_BYTES 5
#define MACSWEEP_SMC_CMD_READ_KEYINFO 9

typedef struct {
    uint8_t major;
    uint8_t minor;
    uint8_t build;
    uint8_t reserved[1];
    uint16_t release;
} MacSweepSMCVers;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} MacSweepSMCLimitData;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} MacSweepSMCKeyInfo;

typedef struct {
    uint32_t key;
    MacSweepSMCVers vers;
    MacSweepSMCLimitData pLimitData;
    MacSweepSMCKeyInfo keyInfo;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[32];
} MacSweepSMCKeyData;

_Static_assert(sizeof(MacSweepSMCKeyData) == 80, "SMCKeyData_t must be 80 bytes");

static uint32_t macsweep_fourcc(const char *str) {
    return ((uint32_t)(uint8_t)str[0] << 24) |
           ((uint32_t)(uint8_t)str[1] << 16) |
           ((uint32_t)(uint8_t)str[2] << 8) |
           ((uint32_t)(uint8_t)str[3]);
}

static bool macsweep_is_valid_temp(double c) {
    return isfinite(c) && c >= 5.0 && c <= 130.0;
}

static bool macsweep_smc_read_temp(io_connect_t conn, const char *keyStr, double *outCelsius) {
    if (!keyStr || strlen(keyStr) != 4 || !outCelsius) {
        return false;
    }

    MacSweepSMCKeyData input;
    MacSweepSMCKeyData output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));

    uint32_t keyCode = macsweep_fourcc(keyStr);
    input.key = keyCode;
    input.data8 = MACSWEEP_SMC_CMD_READ_KEYINFO;

    size_t outputSize = sizeof(output);
    kern_return_t kr = IOConnectCallStructMethod(
        conn,
        MACSWEEP_KERNEL_INDEX_SMC,
        &input,
        sizeof(input),
        &output,
        &outputSize
    );
    if (kr != KERN_SUCCESS || output.result != 0 || output.keyInfo.dataSize == 0 || output.keyInfo.dataSize > 32) {
        return false;
    }

    uint32_t dataSize = output.keyInfo.dataSize;
    uint32_t dataType = output.keyInfo.dataType;

    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));
    input.key = keyCode;
    input.keyInfo.dataSize = dataSize;
    input.data8 = MACSWEEP_SMC_CMD_READ_BYTES;

    outputSize = sizeof(output);
    kr = IOConnectCallStructMethod(
        conn,
        MACSWEEP_KERNEL_INDEX_SMC,
        &input,
        sizeof(input),
        &output,
        &outputSize
    );
    if (kr != KERN_SUCCESS || output.result != 0) {
        return false;
    }

    double celsius = NAN;
    if (dataType == macsweep_fourcc("flt ") && dataSize == 4) {
        float val = 0.0f;
        memcpy(&val, output.bytes, sizeof(float));
        celsius = (double)val;
    } else if (dataType == macsweep_fourcc("sp78") && dataSize == 2) {
        int16_t raw = (int16_t)(((uint16_t)output.bytes[0] << 8) | (uint16_t)output.bytes[1]);
        celsius = (double)raw / 256.0;
    } else if (dataType == macsweep_fourcc("sp87") && dataSize == 2) {
        int16_t raw = (int16_t)(((uint16_t)output.bytes[0] << 8) | (uint16_t)output.bytes[1]);
        celsius = (double)raw / 128.0;
    } else if (dataType == macsweep_fourcc("sp96") && dataSize == 2) {
        int16_t raw = (int16_t)(((uint16_t)output.bytes[0] << 8) | (uint16_t)output.bytes[1]);
        celsius = (double)raw / 64.0;
    }

    if (!macsweep_is_valid_temp(celsius)) {
        return false;
    }

    *outCelsius = celsius;
    return true;
}

typedef struct {
    double sum;
    int count;
} MacSweepAvgAccumulator;

static void macsweep_accum_add(MacSweepAvgAccumulator *acc, double value) {
    if (macsweep_is_valid_temp(value)) {
        acc->sum += value;
        acc->count += 1;
    }
}

static double macsweep_accum_avg(const MacSweepAvgAccumulator *acc) {
    return acc->count > 0 ? (acc->sum / (double)acc->count) : NAN;
}

static void macsweep_read_smc_keys(
    io_connect_t conn,
    const char *const *keys,
    size_t keyCount,
    MacSweepAvgAccumulator *acc
) {
    for (size_t i = 0; i < keyCount; i++) {
        double val = NAN;
        if (macsweep_smc_read_temp(conn, keys[i], &val)) {
            macsweep_accum_add(acc, val);
        }
    }
}

/* ============================================================================
 * 2. Read-Only IOHIDEventSystemClient Temperature Fallback (Apple Silicon)
 * ============================================================================ */

typedef CFTypeRef (*MacSweepHIDCreateFn)(CFAllocatorRef);
typedef void (*MacSweepHIDSetMatchingFn)(CFTypeRef, CFDictionaryRef);
typedef CFArrayRef (*MacSweepHIDCopyServicesFn)(CFTypeRef);
typedef CFTypeRef (*MacSweepHIDServiceCopyPropFn)(CFTypeRef, CFStringRef);
typedef CFTypeRef (*MacSweepHIDServiceCopyEventFn)(CFTypeRef, int64_t, int32_t, int64_t);
typedef double (*MacSweepHIDEventGetFloatFn)(CFTypeRef, int32_t);

typedef struct {
    MacSweepHIDCreateFn createClient;
    MacSweepHIDSetMatchingFn setMatching;
    MacSweepHIDCopyServicesFn copyServices;
    MacSweepHIDServiceCopyPropFn copyProperty;
    MacSweepHIDServiceCopyEventFn copyEvent;
    MacSweepHIDEventGetFloatFn getFloatValue;
    bool loaded;
} MacSweepHIDSymbols;

static const MacSweepHIDSymbols *macsweep_get_hid_symbols(void) {
    static MacSweepHIDSymbols syms;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
        if (!handle) {
            return;
        }
        syms.createClient = (MacSweepHIDCreateFn)dlsym(handle, "IOHIDEventSystemClientCreate");
        syms.setMatching = (MacSweepHIDSetMatchingFn)dlsym(handle, "IOHIDEventSystemClientSetMatching");
        syms.copyServices = (MacSweepHIDCopyServicesFn)dlsym(handle, "IOHIDEventSystemClientCopyServices");
        syms.copyProperty = (MacSweepHIDServiceCopyPropFn)dlsym(handle, "IOHIDServiceClientCopyProperty");
        syms.copyEvent = (MacSweepHIDServiceCopyEventFn)dlsym(handle, "IOHIDServiceClientCopyEvent");
        syms.getFloatValue = (MacSweepHIDEventGetFloatFn)dlsym(handle, "IOHIDEventGetFloatValue");
        syms.loaded = syms.createClient && syms.setMatching && syms.copyServices &&
                      syms.copyProperty && syms.copyEvent && syms.getFloatValue;
    });
    return syms.loaded ? &syms : NULL;
}

static bool macsweep_str_contains_ci(const char *haystack, const char *needle) {
    if (!haystack || !needle) return false;
    return strcasestr(haystack, needle) != NULL;
}

static bool macsweep_str_starts_with(const char *str, const char *prefix) {
    if (!str || !prefix) return false;
    size_t len = strlen(prefix);
    return strncmp(str, prefix, len) == 0;
}

static void macsweep_read_hid_thermals(
    MacSweepAvgAccumulator *cpuAcc,
    MacSweepAvgAccumulator *gpuAcc,
    MacSweepAvgAccumulator *ramDedicatedAcc,
    MacSweepAvgAccumulator *ramSocAcc,
    MacSweepAvgAccumulator *ssdAcc,
    MacSweepAvgAccumulator *batteryAcc
) {
    const MacSweepHIDSymbols *hid = macsweep_get_hid_symbols();
    if (!hid) return;

    CFTypeRef client = hid->createClient(kCFAllocatorDefault);
    if (!client) return;

    int pageVal = 0xFF00;
    int usageVal = 5;
    CFNumberRef pageNum = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &pageVal);
    CFNumberRef usageNum = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usageVal);
    CFDictionaryRef matching = NULL;
    if (pageNum && usageNum) {
        const void *keys[2] = { CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage") };
        const void *vals[2] = { pageNum, usageNum };
        matching = CFDictionaryCreate(
            kCFAllocatorDefault,
            keys,
            vals,
            2,
            &kCFTypeDictionaryKeyCallBacks,
            &kCFTypeDictionaryValueCallBacks
        );
    }
    if (pageNum) CFRelease(pageNum);
    if (usageNum) CFRelease(usageNum);

    if (matching) {
        hid->setMatching(client, matching);
        CFRelease(matching);
    }

    CFArrayRef services = hid->copyServices(client);
    if (!services) {
        CFRelease(client);
        return;
    }

    CFIndex count = CFArrayGetCount(services);
    for (CFIndex i = 0; i < count; i++) {
        CFTypeRef service = CFArrayGetValueAtIndex(services, i);
        if (!service) continue;

        CFTypeRef prop = hid->copyProperty(service, CFSTR("Product"));
        if (!prop) continue;

        char nameBuf[128] = {0};
        if (CFGetTypeID(prop) == CFStringGetTypeID()) {
            CFStringGetCString((CFStringRef)prop, nameBuf, sizeof(nameBuf), kCFStringEncodingUTF8);
        }
        CFRelease(prop);

        if (nameBuf[0] == '\0' || macsweep_str_contains_ci(nameBuf, "tcal")) {
            continue;
        }

        // kIOHIDEventTypeTemperature = 15, kIOHIDEventFieldTemperatureLevel = (15 << 16)
        CFTypeRef event = hid->copyEvent(service, 15, 0, 0);
        if (!event) continue;

        double temp = hid->getFloatValue(event, (15 << 16));
        CFRelease(event);

        if (!macsweep_is_valid_temp(temp)) {
            continue;
        }

        if (macsweep_str_starts_with(nameBuf, "PMU2 tdie") ||
            macsweep_str_contains_ci(nameBuf, "GPU")) {
            macsweep_accum_add(gpuAcc, temp);
        } else if (macsweep_str_starts_with(nameBuf, "PMU tdie") ||
                   macsweep_str_contains_ci(nameBuf, "pACC MTR") ||
                   macsweep_str_contains_ci(nameBuf, "eACC MTR")) {
            macsweep_accum_add(cpuAcc, temp);
        } else if (macsweep_str_contains_ci(nameBuf, "DRAM") ||
                   macsweep_str_contains_ci(nameBuf, "Memory") ||
                   macsweep_str_contains_ci(nameBuf, "MEM")) {
            macsweep_accum_add(ramDedicatedAcc, temp);
        } else if (macsweep_str_contains_ci(nameBuf, "SOC MTR") ||
                   (macsweep_str_starts_with(nameBuf, "PMU tdev") &&
                    !macsweep_str_starts_with(nameBuf, "PMU2"))) {
            macsweep_accum_add(ramSocAcc, temp);
        } else if (macsweep_str_contains_ci(nameBuf, "NAND") ||
                   macsweep_str_contains_ci(nameBuf, "SSD")) {
            macsweep_accum_add(ssdAcc, temp);
        } else if (macsweep_str_contains_ci(nameBuf, "gas gauge") ||
                   macsweep_str_contains_ci(nameBuf, "battery")) {
            macsweep_accum_add(batteryAcc, temp);
        }
    }

    CFRelease(services);
    CFRelease(client);
}

MacSweepThermalSnapshot macsweep_read_thermals(void) {
    MacSweepThermalSnapshot snap;
    snap.cpuCelsius = NAN;
    snap.gpuCelsius = NAN;
    snap.ramCelsius = NAN;
    snap.ramIsUnifiedSoC = false;
    snap.ssdCelsius = NAN;
    snap.batteryCelsius = NAN;
    snap.sensorCount = 0;

    MacSweepAvgAccumulator smcCPU = {0, 0};
    MacSweepAvgAccumulator smcGPU = {0, 0};
    MacSweepAvgAccumulator smcRAM = {0, 0};
    MacSweepAvgAccumulator smcRAMSoC = {0, 0};
    MacSweepAvgAccumulator smcSSD = {0, 0};
    MacSweepAvgAccumulator smcBattery = {0, 0};

    io_service_t smcService = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (smcService != MACH_PORT_NULL) {
        io_connect_t conn = MACH_PORT_NULL;
        if (IOServiceOpen(smcService, mach_task_self(), 0, &conn) == KERN_SUCCESS && conn != MACH_PORT_NULL) {
            static const char *const cpuKeys[] = {
                "Tp09", "Tp0T", "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P",
                "Tp0X", "Tp0b", "Tp0f", "Tp0j", "Tp1h", "Tp1t", "Tp1p", "Tp1l",
                "Te05", "Te0L", "Te0P", "Te0S", "Tf04", "Tf09", "Tf0A", "Tf0B",
                "Tf0D", "Tf0E", "Tc0a", "Tc0b", "Tc0x", "Tc0z", "Tp0A", "Tp0B",
                "Tp0C", "Tp0E",
                "TC0P", "TC0D", "TC0E", "TC0F", "TC0H", "TCXC", "TC0C", "TC1C", "TC2C", "TC3C"
            };
            static const char *const gpuKeys[] = {
                "Tg05", "Tg0D", "Tg0L", "Tg0T", "Tg0f", "Tg0j", "Tg0n", "Tg0U",
                "Tg0X", "Tg0d", "Tg0g", "Tg1Y", "Tg1c", "Tg1g", "Tg04", "Tg0C",
                "Tg0K", "Tg0S", "Tg0p", "Tg0q", "Tg0r", "Tg0s",
                "TG0P", "TG0D", "TG0H", "TG1D", "TGDD", "TCGC"
            };
            static const char *const ramDedicatedKeys[] = {
                "TM0P", "TM0S", "TM1P", "TM1S", "Tm0P", "Tm0p", "Tm1p", "Tm2p"
            };
            static const char *const ramSocKeys[] = {
                "Ts0P", "Ts0S", "TS0C", "Tp02"
            };
            static const char *const ssdKeys[] = {
                "TH0a", "TH0b", "TH0A", "TH0B", "TH0x", "TH0P", "TH0F", "TH0R", "TH1a", "TH1b", "TH1x"
            };
            static const char *const batteryKeys[] = {
                "TB0T", "TB1T", "TB2T"
            };

            macsweep_read_smc_keys(conn, cpuKeys, sizeof(cpuKeys) / sizeof(cpuKeys[0]), &smcCPU);
            macsweep_read_smc_keys(conn, gpuKeys, sizeof(gpuKeys) / sizeof(gpuKeys[0]), &smcGPU);
            macsweep_read_smc_keys(conn, ramDedicatedKeys, sizeof(ramDedicatedKeys) / sizeof(ramDedicatedKeys[0]), &smcRAM);
            macsweep_read_smc_keys(conn, ramSocKeys, sizeof(ramSocKeys) / sizeof(ramSocKeys[0]), &smcRAMSoC);
            macsweep_read_smc_keys(conn, ssdKeys, sizeof(ssdKeys) / sizeof(ssdKeys[0]), &smcSSD);
            macsweep_read_smc_keys(conn, batteryKeys, sizeof(batteryKeys) / sizeof(batteryKeys[0]), &smcBattery);

            IOServiceClose(conn);
        }
        IOObjectRelease(smcService);
    }

    MacSweepAvgAccumulator hidCPU = {0, 0};
    MacSweepAvgAccumulator hidGPU = {0, 0};
    MacSweepAvgAccumulator hidRAM = {0, 0};
    MacSweepAvgAccumulator hidRAMSoC = {0, 0};
    MacSweepAvgAccumulator hidSSD = {0, 0};
    MacSweepAvgAccumulator hidBattery = {0, 0};

    // Always collect HID if any primary sensor was missing from SMC (common on Apple Silicon M1-M5).
    if (smcCPU.count == 0 || smcGPU.count == 0 || smcRAM.count == 0 || smcSSD.count == 0 || smcBattery.count == 0) {
        macsweep_read_hid_thermals(&hidCPU, &hidGPU, &hidRAM, &hidRAMSoC, &hidSSD, &hidBattery);
    }

    snap.cpuCelsius = smcCPU.count > 0 ? macsweep_accum_avg(&smcCPU) : macsweep_accum_avg(&hidCPU);
    snap.gpuCelsius = smcGPU.count > 0 ? macsweep_accum_avg(&smcGPU) : macsweep_accum_avg(&hidGPU);

    if (smcRAM.count > 0) {
        snap.ramCelsius = macsweep_accum_avg(&smcRAM);
        snap.ramIsUnifiedSoC = false;
    } else if (hidRAM.count > 0) {
        snap.ramCelsius = macsweep_accum_avg(&hidRAM);
        snap.ramIsUnifiedSoC = false;
    } else if (smcRAMSoC.count > 0) {
        snap.ramCelsius = macsweep_accum_avg(&smcRAMSoC);
        snap.ramIsUnifiedSoC = true;
    } else if (hidRAMSoC.count > 0) {
        snap.ramCelsius = macsweep_accum_avg(&hidRAMSoC);
        snap.ramIsUnifiedSoC = true;
    }

    snap.ssdCelsius = hidSSD.count > 0 ? macsweep_accum_avg(&hidSSD) : macsweep_accum_avg(&smcSSD);
    snap.batteryCelsius = smcBattery.count > 0 ? macsweep_accum_avg(&smcBattery) : macsweep_accum_avg(&hidBattery);

    snap.sensorCount = smcCPU.count + smcGPU.count + smcRAM.count + smcRAMSoC.count + smcSSD.count + smcBattery.count +
                       hidCPU.count + hidGPU.count + hidRAM.count + hidRAMSoC.count + hidSSD.count + hidBattery.count;

    return snap;
}

/* ============================================================================
 * 3. Read-Only NVMe SMART Health Reader
 * ============================================================================ */

#if !MACSWEEP_HAS_NVME_HEADER

#define kIOPropertyNVMeSMARTCapableKey "NVMe SMART Capable"

#define kIONVMeSMARTUserClientTypeID CFUUIDGetConstantUUIDWithBytes(NULL, \
    0xAA, 0x0F, 0xA6, 0xF9, 0xC2, 0xD6, 0x45, 0x7F, \
    0xB1, 0x0B, 0x59, 0xA1, 0x32, 0x53, 0x29, 0x2F)

#define kIONVMeSMARTInterfaceID CFUUIDGetConstantUUIDWithBytes(NULL, \
    0xCC, 0xD1, 0xDB, 0x19, 0xFD, 0x9A, 0x4D, 0xAF, \
    0xBF, 0x95, 0x12, 0x45, 0x4B, 0x23, 0x0A, 0xB6)

#pragma pack(push, 1)
typedef struct NVMeSMARTData {
    uint8_t CRITICAL_WARNING;
    uint16_t TEMPERATURE;
    uint8_t AVAILABLE_SPARE;
    uint8_t AVAILABLE_SPARE_THRESHOLD;
    uint8_t PERCENTAGE_USED;
    uint8_t RESERVED1[26];
    uint64_t DATA_UNITS_READ[2];
    uint64_t DATA_UNITS_WRITTEN[2];
    uint64_t HOST_READ_COMMANDS[2];
    uint64_t HOST_WRITE_COMMANDS[2];
    uint64_t CONTROLLER_BUSY_TIME[2];
    uint64_t POWER_CYCLES[2];
    uint64_t POWER_ON_HOURS[2];
    uint64_t UNSAFE_SHUTDOWNS[2];
    uint64_t MEDIA_ERRORS[2];
    uint64_t NUM_ERROR_INFO_LOG_ENTRIES[2];
    uint8_t RESERVED2[320];
} NVMeSMARTData;
#pragma pack(pop)

typedef struct IONVMeSMARTInterface {
    IUNKNOWN_C_GUTS;
    UInt16 version;
    UInt16 revision;
    IOReturn (*SMARTReadData)(void *interface, NVMeSMARTData *data);
    IOReturn (*GetIdentifyData)(void *interface, void *data, uint32_t inNamespace);
    UInt64 reserved0;
    UInt64 reserved1;
    IOReturn (*GetLogPage)(void *interface, void *data, uint32_t inLogPageId, uint32_t inNumDWords);
} IONVMeSMARTInterface;

#endif /* !MACSWEEP_HAS_NVME_HEADER */

static void macsweep_trim_copy(char *dst, size_t dstSize, CFStringRef src) {
    if (!dst || dstSize == 0 || !src) return;
    char tmp[128] = {0};
    if (!CFStringGetCString(src, tmp, sizeof(tmp), kCFStringEncodingUTF8)) {
        return;
    }
    size_t len = strlen(tmp);
    while (len > 0 && (tmp[len - 1] == ' ' || tmp[len - 1] == '\t' || tmp[len - 1] == '\n')) {
        tmp[--len] = '\0';
    }
    const char *start = tmp;
    while (*start == ' ' || *start == '\t') {
        start++;
    }
    snprintf(dst, dstSize, "%s", start);
}

static void macsweep_extract_drive_model(io_service_t service, char *outModel, size_t outSize) {
    if (!outModel || outSize == 0) return;
    outModel[0] = '\0';

    CFTypeRef modelProp = IORegistryEntrySearchCFProperty(
        service,
        kIOServicePlane,
        CFSTR("Model"),
        kCFAllocatorDefault,
        kIORegistryIterateRecursively | kIORegistryIterateParents
    );
    if (modelProp) {
        if (CFGetTypeID(modelProp) == CFStringGetTypeID()) {
            macsweep_trim_copy(outModel, outSize, (CFStringRef)modelProp);
        }
        CFRelease(modelProp);
    }

    if (outModel[0] != '\0') return;

    CFTypeRef devChar = IORegistryEntrySearchCFProperty(
        service,
        kIOServicePlane,
        CFSTR("Device Characteristics"),
        kCFAllocatorDefault,
        kIORegistryIterateRecursively
    );
    if (devChar) {
        if (CFGetTypeID(devChar) == CFDictionaryGetTypeID()) {
            CFTypeRef prodName = CFDictionaryGetValue((CFDictionaryRef)devChar, CFSTR("Product Name"));
            if (prodName && CFGetTypeID(prodName) == CFStringGetTypeID()) {
                macsweep_trim_copy(outModel, outSize, (CFStringRef)prodName);
            }
        }
        CFRelease(devChar);
    }
}

MacSweepNVMeSMARTInfo macsweep_read_nvme_smart(void) {
    MacSweepNVMeSMARTInfo info;
    memset(&info, 0, sizeof(info));
    info.temperatureCelsius = NAN;

    CFMutableDictionaryRef matching = IOServiceMatching("IOService");
    if (!matching) return info;

    const void *propKeys[1] = { CFSTR(kIOPropertyNVMeSMARTCapableKey) };
    const void *propVals[1] = { kCFBooleanTrue };
    CFDictionaryRef propMatch = CFDictionaryCreate(
        kCFAllocatorDefault,
        propKeys,
        propVals,
        1,
        &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks
    );
    if (!propMatch) {
        CFRelease(matching);
        return info;
    }

    CFDictionarySetValue(matching, CFSTR(kIOPropertyMatchKey), propMatch);
    CFRelease(propMatch);

    io_iterator_t iterator = MACH_PORT_NULL;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) != KERN_SUCCESS) {
        return info;
    }

    io_service_t service = MACH_PORT_NULL;
    while ((service = IOIteratorNext(iterator)) != MACH_PORT_NULL) {
        IOCFPlugInInterface **plugInInterface = NULL;
        SInt32 score = 0;
        kern_return_t kr = IOCreatePlugInInterfaceForService(
            service,
            kIONVMeSMARTUserClientTypeID,
            kIOCFPlugInInterfaceID,
            &plugInInterface,
            &score
        );
        if (kr != kIOReturnSuccess || !plugInInterface) {
            IOObjectRelease(service);
            continue;
        }

        IONVMeSMARTInterface **smartInterface = NULL;
        HRESULT hr = (*plugInInterface)->QueryInterface(
            plugInInterface,
            CFUUIDGetUUIDBytes(kIONVMeSMARTInterfaceID),
            (LPVOID *)&smartInterface
        );

        if (hr == S_OK && smartInterface && (*smartInterface)->SMARTReadData) {
            NVMeSMARTData smartData;
            memset(&smartData, 0, sizeof(smartData));
            if ((*smartInterface)->SMARTReadData(smartInterface, &smartData) == kIOReturnSuccess) {
                info.available = true;
                info.criticalWarning = smartData.CRITICAL_WARNING;
                info.percentageUsed = smartData.PERCENTAGE_USED;
                info.availableSpare = smartData.AVAILABLE_SPARE;
                info.availableSpareThreshold = smartData.AVAILABLE_SPARE_THRESHOLD;

                if (smartData.TEMPERATURE > 200 && smartData.TEMPERATURE < 500) {
                    info.temperatureCelsius = (double)smartData.TEMPERATURE - 273.15;
                }

                info.dataUnitsReadLow = smartData.DATA_UNITS_READ[0];
                info.dataUnitsWrittenLow = smartData.DATA_UNITS_WRITTEN[0];
                info.powerCycles = smartData.POWER_CYCLES[0];
                info.powerOnHours = smartData.POWER_ON_HOURS[0];
                info.unsafeShutdowns = smartData.UNSAFE_SHUTDOWNS[0];
                info.mediaErrors = smartData.MEDIA_ERRORS[0];
                macsweep_extract_drive_model(service, info.modelName, sizeof(info.modelName));
            }
            (*smartInterface)->Release(smartInterface);
        }

        IODestroyPlugInInterface(plugInInterface);
        IOObjectRelease(service);

        if (info.available) {
            break;
        }
    }

    IOObjectRelease(iterator);
    return info;
}
