#ifndef CPULSE_H
#define CPULSE_H

#include <stdint.h>

// Sensor kinds, classified once from the sensor name.
enum {
    PULSE_SENSOR_OTHER = 0,
    PULSE_SENSOR_CPU = 1,   // pACC / eACC MTR Temp Sensor*
    PULSE_SENSOR_GPU = 2,   // GPU MTR Temp Sensor*
    PULSE_SENSOR_SOC = 3,   // PMU tdie*
};

typedef struct {
    char name[64];
    double value;
    int kind;
} PulseSensor;

/// Apple Silicon temperature sensors via IOHID. The client and the service list are
/// created on the first call and reused. Only sensors whose kind bit is set in
/// `kind_mask` (1 << PULSE_SENSOR_*) are read: some sensors (battery gas gauge) are slow.
/// Returns the number of sensors written.
int pulse_hid_temperatures(PulseSensor *out, int max, int kind_mask);

/// SMC. The connection is opened once and kept. Return 1 on success.
int pulse_smc_open(void);
int pulse_smc_read(const char *key, double *out);
int pulse_smc_key_count(void);
int pulse_smc_key_at(int index, char out_key[5], char out_type[5]);

/// IOReport "Energy Model" average power since the previous call, in watts.
/// Returns 1 when values are valid (the first call only takes a baseline).
typedef struct {
    double cpu_w;
    double gpu_w;
    double ane_w;
    double dram_w;
} PulsePower;
int pulse_power_sample(PulsePower *out);

/// Total bytes received/sent on up, non-loopback interfaces (64-bit counters).
int pulse_net_bytes(uint64_t *in_bytes, uint64_t *out_bytes);

/// Processes.
int pulse_proc_list(int *pids, int max);
int pulse_proc_usage(int pid, uint64_t *cpu_ns, uint64_t *footprint);
int pulse_proc_path(int pid, char *buf, int size);
int pulse_proc_name(int pid, char *buf, int size);

#endif
