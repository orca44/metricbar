#pragma once
#include <stdint.h>

/// Temperatures in °C; NaN when unavailable.
typedef struct {
    double cpu;      // mean of the CPU die sensors
    double gpu;      // mean of the GPU die sensors; NaN when they can't be told apart from the CPU's
    double hottest;  // hottest die sensor
    double ssd;      // NAND (internal SSD)
} mb_temps;

typedef struct {
    double rpm, minRpm, maxRpm;
} mb_fan;

/// Die temperatures from the SMC, or the HID sensor API where the SMC has none. Experimental.
mb_temps mb_read_temps(void);

/// SMC fan readings. Returns the fan count, or -1 if the SMC can't be read.
int mb_read_fans(mb_fan *out, int capacity);

/// GPU power in watts since the previous call (IOReport, private). NaN on the first call or if unavailable.
double mb_gpu_watts(void);

/// Cumulative bytes across active Ethernet/Wi-Fi interfaces. Returns 0 on success.
int mb_net_bytes(uint64_t *bytesIn, uint64_t *bytesOut);

/// Cumulative bytes across block storage drivers. Returns 0 on success.
int mb_disk_bytes(uint64_t *bytesRead, uint64_t *bytesWritten);

/// GPU utilization (0-100) and memory in use (bytes). Returns 0 on success.
int mb_gpu_stats(double *utilization, uint64_t *memoryInUse);
