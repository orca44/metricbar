#include "CSensors.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <math.h>
#include <stddef.h>
#include <net/if.h>
#include <net/if_dl.h>
#include <net/if_types.h>
#include <net/route.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/sysctl.h>
#include <time.h>

// MARK: - Private API declarations

typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEvent *IOHIDEventRef;
extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef, CFDictionaryRef);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef, CFStringRef);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef, int64_t, int32_t, int64_t);
extern double IOHIDEventGetFloatValue(IOHIDEventRef, int32_t);

typedef struct IOReportSubscription *IOReportSubscriptionRef;
extern CFDictionaryRef IOReportCopyChannelsInGroup(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t);
extern IOReportSubscriptionRef IOReportCreateSubscription(void *, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t, CFTypeRef);
extern CFDictionaryRef IOReportCreateSamples(IOReportSubscriptionRef, CFMutableDictionaryRef, CFTypeRef);
extern CFDictionaryRef IOReportCreateSamplesDelta(CFDictionaryRef, CFDictionaryRef, CFTypeRef);
extern CFStringRef IOReportChannelGetChannelName(CFDictionaryRef);
extern CFStringRef IOReportChannelGetUnitLabel(CFDictionaryRef);
extern int64_t IOReportSimpleGetIntegerValue(CFDictionaryRef, int32_t);

// MARK: - Temperatures (HID event system)

enum { kTempEvent = 15, kSensorIgnore = 0, kSensorDie = 1, kSensorNand = 2, kMaxSensors = 512 };

static IOHIDEventSystemClientRef hidClient;
static CFArrayRef hidServices;
static int hidKinds[kMaxSensors];
static CFIndex hidCount;

static void hid_init(void) {
    if (hidClient) return;
    hidClient = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (!hidClient) return;

    int page = 0xff00, usage = 5;  // Apple vendor page, temperature sensors
    CFNumberRef p = CFNumberCreate(NULL, kCFNumberIntType, &page);
    CFNumberRef u = CFNumberCreate(NULL, kCFNumberIntType, &usage);
    const void *keys[] = {CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage")};
    const void *vals[] = {p, u};
    CFDictionaryRef match = CFDictionaryCreate(NULL, keys, vals, 2, &kCFTypeDictionaryKeyCallBacks,
                                               &kCFTypeDictionaryValueCallBacks);
    IOHIDEventSystemClientSetMatching(hidClient, match);
    CFRelease(match);
    CFRelease(p);
    CFRelease(u);

    hidServices = IOHIDEventSystemClientCopyServices(hidClient);
    hidCount = hidServices ? CFArrayGetCount(hidServices) : 0;
    if (hidCount > kMaxSensors) hidCount = kMaxSensors;

    // Classify each sensor once by name.
    for (CFIndex i = 0; i < hidCount; i++) {
        IOHIDServiceClientRef s = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(hidServices, i);
        CFStringRef name = IOHIDServiceClientCopyProperty(s, CFSTR("Product"));
        char buf[128] = "";
        if (name) {
            CFStringGetCString(name, buf, sizeof buf, kCFStringEncodingUTF8);
            CFRelease(name);
        }
        if (strncmp(buf, "PMU tdie", 8) == 0) hidKinds[i] = kSensorDie;
        else if (strstr(buf, "NAND")) hidKinds[i] = kSensorNand;
        else hidKinds[i] = kSensorIgnore;
    }
}

/// HID sensors: the SSD, plus the die average and hottest when `dies` is set. Reading the
/// ~70 die sensors takes about 30 ms, and on M5 chips they lag far behind the real die
/// temperature, so they're only a fallback for Macs whose SMC has no die keys.
static void hid_read(int dies, double *avg, double *hottest, double *nand) {
    hid_init();
    double sum = 0, hot = -INFINITY, ssd = -INFINITY;
    int n = 0;
    for (CFIndex i = 0; i < hidCount; i++) {
        if (hidKinds[i] == kSensorIgnore || (hidKinds[i] == kSensorDie && !dies)) continue;
        IOHIDServiceClientRef s = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(hidServices, i);
        IOHIDEventRef e = IOHIDServiceClientCopyEvent(s, kTempEvent, 0, 0);
        if (!e) continue;
        double v = IOHIDEventGetFloatValue(e, kTempEvent << 16);
        CFRelease(e);
        if (v < 1 || v > 130) continue;  // some sensors report junk (e.g. -9200)
        if (hidKinds[i] == kSensorDie) {
            sum += v;
            n++;
            if (v > hot) hot = v;
        } else if (v > ssd) {
            ssd = v;
        }
    }
    *avg = n > 0 ? sum / n : NAN;
    *hottest = n > 0 ? hot : NAN;
    *nand = ssd > -INFINITY ? ssd : NAN;
}

// MARK: - Fans (SMC)

typedef struct { char major, minor, build, reserved; UInt16 release; } SMCVersion;
typedef struct { UInt16 version, length; UInt32 cpu, gpu, mem; } SMCPLimit;
typedef struct { UInt32 dataSize, dataType; char dataAttributes; } SMCKeyInfo;
typedef struct {
    UInt32 key;
    SMCVersion vers;
    SMCPLimit pLimit;
    SMCKeyInfo keyInfo;
    char result, status, data8;
    UInt32 data32;
    unsigned char bytes[32];
} SMCParam;

static io_connect_t smcConn;
static int smcState;  // 0 unopened, 1 open, -1 failed

static UInt32 fourcc(const char *s) {
    return (UInt32)s[0] << 24 | (UInt32)s[1] << 16 | (UInt32)s[2] << 8 | (UInt32)s[3];
}

static int smc_open(void) {
    if (smcState) return smcState > 0;
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!svc || IOServiceOpen(svc, mach_task_self(), 0, &smcConn) != KERN_SUCCESS) {
        if (svc) IOObjectRelease(svc);
        smcState = -1;
        return 0;
    }
    IOObjectRelease(svc);
    smcState = 1;
    return 1;
}

enum { kSMCReadBytes = 5, kSMCKeyAtIndex = 8, kSMCKeyInfo = 9 };

/// One read-only SMC request. Returns 0 on success.
static int smc_call(SMCParam *in, SMCParam *out) {
    size_t size = sizeof(SMCParam);
    memset(out, 0, sizeof *out);
    return IOConnectCallStructMethod(smcConn, 2, in, sizeof *in, out, &size) != KERN_SUCCESS || out->result;
}

static double smc_number(const char *key) {
    SMCParam in = {0}, out;
    in.key = fourcc(key);
    in.data8 = kSMCKeyInfo;
    if (smc_call(&in, &out)) return NAN;
    in.keyInfo = out.keyInfo;
    in.data8 = kSMCReadBytes;
    if (smc_call(&in, &out)) return NAN;

    UInt32 type = in.keyInfo.dataType;
    if (type == fourcc("flt ") && in.keyInfo.dataSize == 4) {
        float f;
        memcpy(&f, out.bytes, 4);
        return f;
    }
    if (type == fourcc("fpe2")) return ((out.bytes[0] << 8) | out.bytes[1]) / 4.0;
    if (type == fourcc("ui8 ")) return out.bytes[0];
    if (type == fourcc("ui16")) return (out.bytes[0] << 8) | out.bytes[1];
    if (type == fourcc("ui32")) return (UInt32)out.bytes[0] << 24 | (UInt32)out.bytes[1] << 16 | (UInt32)out.bytes[2] << 8 | out.bytes[3];
    return NAN;
}

int mb_read_fans(mb_fan *out, int capacity) {
    if (!smc_open()) return -1;
    double count = smc_number("FNum");
    if (isnan(count)) return -1;
    int n = (int)count < capacity ? (int)count : capacity;
    char key[5];
    for (int i = 0; i < n; i++) {
        snprintf(key, sizeof key, "F%dAc", i);
        out[i].rpm = smc_number(key);
        snprintf(key, sizeof key, "F%dMn", i);
        out[i].minRpm = smc_number(key);
        snprintf(key, sizeof key, "F%dMx", i);
        out[i].maxRpm = smc_number(key);
    }
    return n;
}

// MARK: - Die temperatures (SMC)

// Apple silicon names its die sensors by block: Tp, Te and Tm for the CPU clusters
// (matching the P, E and M cluster types), Tg for the GPU. Voltage regulators (TV…),
// the SSD and the case have their own prefixes and are left out.
//
// An M5 Max has about 150 of these, and each read takes 0.1–0.2 ms, so only a few evenly
// spaced keys per block are read. Their average stays within a degree of the full set's.
enum { kMaxDieKeys = 512, kKeysPerBlock = 8 };
typedef struct { UInt32 key; SMCKeyInfo info; } DieKey;
static DieKey dieKeys[2][kKeysPerBlock];  // [0] CPU, [1] GPU
static int dieCount[2];
static int diesListed;

static int smc_read_float(DieKey k, float *v) {
    SMCParam in = {0}, out;
    in.key = k.key;
    in.keyInfo = k.info;
    in.data8 = kSMCReadBytes;
    if (smc_call(&in, &out)) return 0;
    memcpy(v, out.bytes, 4);
    return *v >= 1 && *v <= 130;  // unused sensors read 0 or junk
}

/// Lists the SMC's die-temperature keys once and keeps a sample of each block.
static void smc_find_dies(void) {
    diesListed = 1;
    static DieKey found[2][kMaxDieKeys];
    int count[2] = {0, 0};
    double total = smc_number("#KEY");  // how many keys the SMC has
    for (UInt32 i = 0; !isnan(total) && i < (UInt32)total; i++) {
        SMCParam in = {0}, out;
        in.data8 = kSMCKeyAtIndex;
        in.data32 = i;
        if (smc_call(&in, &out)) continue;
        UInt32 key = out.key;
        char a = (char)(key >> 24), b = (char)(key >> 16);
        if (a != 'T' || (b != 'p' && b != 'e' && b != 'm' && b != 'g')) continue;
        in.key = key;
        in.data8 = kSMCKeyInfo;
        if (smc_call(&in, &out)) continue;
        if (out.keyInfo.dataType != fourcc("flt ") || out.keyInfo.dataSize != 4) continue;
        DieKey k = {key, out.keyInfo};
        float v;
        int gpu = b == 'g';
        if (count[gpu] < kMaxDieKeys && smc_read_float(k, &v)) found[gpu][count[gpu]++] = k;
    }
    for (int g = 0; g < 2; g++) {
        int keep = count[g] < kKeysPerBlock ? count[g] : kKeysPerBlock;
        for (int j = 0; j < keep; j++) dieKeys[g][j] = found[g][j * count[g] / keep];
        dieCount[g] = keep;
    }
}

mb_temps mb_read_temps(void) {
    mb_temps t = {NAN, NAN, NAN, NAN};
    if (!diesListed && smc_open()) smc_find_dies();

    double sum[2] = {0, 0}, hottest = -INFINITY;
    int n[2] = {0, 0};
    for (int g = 0; g < 2; g++) {
        for (int j = 0; j < dieCount[g]; j++) {
            float v;
            if (!smc_read_float(dieKeys[g][j], &v)) continue;
            sum[g] += v;
            n[g]++;
            if (v > hottest) hottest = v;
        }
    }
    double hidAvg, hidHot;
    hid_read(n[0] == 0, &hidAvg, &hidHot, &t.ssd);
    if (n[0] > 0) {
        t.cpu = sum[0] / n[0];
        t.gpu = n[1] > 0 ? sum[1] / n[1] : NAN;
        t.hottest = hottest;
    } else {
        t.cpu = hidAvg;  // no SMC die keys: the HID sensors cover the whole chip
        t.hottest = hidHot;
    }
    return t;
}

// MARK: - GPU power (IOReport energy counters)

static IOReportSubscriptionRef ioreport;
static CFMutableDictionaryRef ioreportChannels, ioreportSubscribed;
static CFDictionaryRef ioreportPrevious;
static double ioreportPreviousTime;
static int ioreportState;  // 0 unopened, 1 open, -1 failed

static double monotonic_seconds(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + ts.tv_nsec * 1e-9;
}

static double joules_per_unit(CFStringRef unit) {
    if (!unit) return 0;
    if (CFStringCompare(unit, CFSTR("nJ"), 0) == kCFCompareEqualTo) return 1e-9;
    if (CFStringCompare(unit, CFSTR("uJ"), 0) == kCFCompareEqualTo) return 1e-6;
    if (CFStringCompare(unit, CFSTR("µJ"), 0) == kCFCompareEqualTo) return 1e-6;
    if (CFStringCompare(unit, CFSTR("mJ"), 0) == kCFCompareEqualTo) return 1e-3;
    return 0;
}

double mb_gpu_watts(void) {
    if (ioreportState == 0) {
        CFDictionaryRef channels = IOReportCopyChannelsInGroup(CFSTR("Energy Model"), NULL, 0, 0, 0);
        if (channels) {
            ioreportChannels = CFDictionaryCreateMutableCopy(NULL, 0, channels);
            CFRelease(channels);
            // Subscribe to the GPU channel only; sampling all ~370 energy channels costs real CPU time.
            CFArrayRef all = CFDictionaryGetValue(ioreportChannels, CFSTR("IOReportChannels"));
            if (all) {
                CFMutableArrayRef gpuOnly = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
                for (CFIndex i = 0; i < CFArrayGetCount(all); i++) {
                    CFDictionaryRef ch = CFArrayGetValueAtIndex(all, i);
                    CFStringRef name = IOReportChannelGetChannelName(ch);
                    if (name && CFStringCompare(name, CFSTR("GPU Energy"), 0) == kCFCompareEqualTo) {
                        CFArrayAppendValue(gpuOnly, ch);
                    }
                }
                if (CFArrayGetCount(gpuOnly) > 0) CFDictionarySetValue(ioreportChannels, CFSTR("IOReportChannels"), gpuOnly);
                CFRelease(gpuOnly);
            }
            ioreport = IOReportCreateSubscription(NULL, ioreportChannels, &ioreportSubscribed, 0, NULL);
        }
        ioreportState = ioreport ? 1 : -1;
    }
    if (ioreportState < 0) return NAN;

    CFDictionaryRef sample = IOReportCreateSamples(ioreport, ioreportSubscribed, NULL);
    if (!sample) return NAN;
    double now = monotonic_seconds();
    double watts = NAN;

    if (ioreportPrevious) {
        CFDictionaryRef delta = IOReportCreateSamplesDelta(ioreportPrevious, sample, NULL);
        double elapsed = now - ioreportPreviousTime;
        if (delta && elapsed > 0) {
            CFArrayRef items = CFDictionaryGetValue(delta, CFSTR("IOReportChannels"));
            for (CFIndex i = 0; items && i < CFArrayGetCount(items); i++) {
                CFDictionaryRef ch = CFArrayGetValueAtIndex(items, i);
                CFStringRef name = IOReportChannelGetChannelName(ch);
                if (name && CFStringCompare(name, CFSTR("GPU Energy"), 0) == kCFCompareEqualTo) {
                    double joules = IOReportSimpleGetIntegerValue(ch, 0) * joules_per_unit(IOReportChannelGetUnitLabel(ch));
                    watts = joules / elapsed;
                    break;
                }
            }
        }
        if (delta) CFRelease(delta);
        CFRelease(ioreportPrevious);
    }
    ioreportPrevious = sample;
    ioreportPreviousTime = now;
    return watts;
}

// MARK: - Network

int mb_net_bytes(uint64_t *bytesIn, uint64_t *bytesOut) {
    int mib[6] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0};
    size_t len = 0;
    if (sysctl(mib, 6, NULL, &len, NULL, 0) < 0) return -1;
    char *buf = malloc(len);
    if (!buf) return -1;
    if (sysctl(mib, 6, buf, &len, NULL, 0) < 0) {
        free(buf);
        return -1;
    }

    uint64_t in = 0, out = 0;
    char *end = buf + len;
    // Every message starts with its length, version and type (4 bytes). Messages of other
    // types can be shorter than an interface header, so only IFINFO2 is checked for its full size.
    for (char *p = buf; p + offsetof(struct if_msghdr, ifm_addrs) <= end;) {
        struct if_msghdr *ifm = (struct if_msghdr *)p;
        // Stop at a malformed or truncated message rather than read past the buffer.
        if (ifm->ifm_msglen == 0 || ifm->ifm_msglen > end - p) break;
        if (ifm->ifm_type == RTM_IFINFO2 &&
            ifm->ifm_msglen >= sizeof(struct if_msghdr2) + offsetof(struct sockaddr_dl, sdl_data)) {
            struct if_msghdr2 *if2 = (struct if_msghdr2 *)p;
            struct sockaddr_dl *sdl = (struct sockaddr_dl *)(if2 + 1);
            char name[IFNAMSIZ] = {0};
            size_t room = ifm->ifm_msglen - sizeof(struct if_msghdr2) - offsetof(struct sockaddr_dl, sdl_data);
            size_t nlen = sdl->sdl_nlen;
            if (nlen > IFNAMSIZ - 1) nlen = IFNAMSIZ - 1;
            if (nlen > room) nlen = room;
            memcpy(name, sdl->sdl_data, nlen);

            // Physical Ethernet/Wi-Fi only: skip loopback, VPN tunnels, bridges and AirDrop links.
            int skip = !(if2->ifm_flags & IFF_UP) || (if2->ifm_flags & IFF_LOOPBACK) ||
                       if2->ifm_data.ifi_type != IFT_ETHER || !strncmp(name, "awdl", 4) ||
                       !strncmp(name, "llw", 3) || !strncmp(name, "anpi", 4) || !strncmp(name, "ap", 2);
            if (!skip) {
                in += if2->ifm_data.ifi_ibytes;
                out += if2->ifm_data.ifi_obytes;
            }
        }
        p += ifm->ifm_msglen;
    }
    free(buf);
    *bytesIn = in;
    *bytesOut = out;
    return 0;
}

// MARK: - Disk and GPU (IORegistry)

static uint64_t dict_u64(CFDictionaryRef d, CFStringRef key) {
    CFNumberRef n = CFDictionaryGetValue(d, key);
    int64_t v = 0;
    if (n && CFGetTypeID(n) == CFNumberGetTypeID()) CFNumberGetValue(n, kCFNumberSInt64Type, &v);
    return v > 0 ? (uint64_t)v : 0;
}

/// Calls `fn` with the dictionary property `prop` of every service of class `cls`.
static int each_service_dict(const char *cls, CFStringRef prop, void (*fn)(CFDictionaryRef, void *), void *ctx) {
    io_iterator_t it;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(cls), &it) != KERN_SUCCESS) return -1;
    int found = 0;
    io_registry_entry_t entry;
    while ((entry = IOIteratorNext(it))) {
        CFTypeRef value = IORegistryEntryCreateCFProperty(entry, prop, kCFAllocatorDefault, 0);
        if (value) {
            if (CFGetTypeID(value) == CFDictionaryGetTypeID()) {
                fn((CFDictionaryRef)value, ctx);
                found = 1;
            }
            CFRelease(value);
        }
        IOObjectRelease(entry);
    }
    IOObjectRelease(it);
    return found ? 0 : -1;
}

typedef struct { uint64_t a, b; double util; } Totals;

static void add_disk(CFDictionaryRef stats, void *ctx) {
    Totals *t = ctx;
    t->a += dict_u64(stats, CFSTR("Bytes (Read)"));
    t->b += dict_u64(stats, CFSTR("Bytes (Write)"));
}

int mb_disk_bytes(uint64_t *bytesRead, uint64_t *bytesWritten) {
    Totals t = {0};
    if (each_service_dict("IOBlockStorageDriver", CFSTR("Statistics"), add_disk, &t) != 0) return -1;
    *bytesRead = t.a;
    *bytesWritten = t.b;
    return 0;
}

static void add_gpu(CFDictionaryRef stats, void *ctx) {
    Totals *t = ctx;
    double u = (double)dict_u64(stats, CFSTR("Device Utilization %"));
    if (u > t->util) t->util = u;
    t->a += dict_u64(stats, CFSTR("In use system memory"));
}

int mb_gpu_stats(double *utilization, uint64_t *memoryInUse) {
    Totals t = {0};
    if (each_service_dict("IOAccelerator", CFSTR("PerformanceStatistics"), add_gpu, &t) != 0) return -1;
    *utilization = t.util;
    *memoryInUse = t.a;
    return 0;
}
