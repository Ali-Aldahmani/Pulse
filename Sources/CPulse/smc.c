// System Management Controller access through the AppleSMC user client.
// No root needed for reads.

#include "CPulse.h"
#include <IOKit/IOKitLib.h>
#include <string.h>

typedef struct {
    unsigned char major, minor, build, reserved;
    unsigned short release;
} SMCVers;

typedef struct {
    uint16_t version, length;
    uint32_t cpuPLimit, gpuPLimit, memPLimit;
} SMCPLimit;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} SMCKeyInfo;

typedef struct {
    uint32_t key;
    SMCVers vers;
    SMCPLimit pLimitData;
    SMCKeyInfo keyInfo;
    uint8_t result, status, data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCParam;

_Static_assert(sizeof(SMCParam) == 80, "SMCParam must match the kernel's 80-byte layout");

#define KERNEL_INDEX_SMC 2
#define SMC_CMD_READ_BYTES 5
#define SMC_CMD_READ_INDEX 8
#define SMC_CMD_READ_KEYINFO 9

static io_connect_t g_conn;
static int g_state; // 0 = not tried, 1 = open, -1 = unavailable

// Small cache so a key's type/size is looked up once, not every tick.
#define CACHE_SIZE 128
static struct { uint32_t key; SMCKeyInfo info; } g_cache[CACHE_SIZE];
static int g_cache_count;

static uint32_t fourcc(const char *s) {
    return ((uint32_t)(uint8_t)s[0] << 24) | ((uint32_t)(uint8_t)s[1] << 16) |
           ((uint32_t)(uint8_t)s[2] << 8) | (uint32_t)(uint8_t)s[3];
}

static void unfourcc(uint32_t v, char out[5]) {
    out[0] = (char)(v >> 24);
    out[1] = (char)(v >> 16);
    out[2] = (char)(v >> 8);
    out[3] = (char)v;
    out[4] = 0;
}

int pulse_smc_open(void) {
    if (g_state) return g_state == 1;
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!svc) { g_state = -1; return 0; }
    kern_return_t kr = IOServiceOpen(svc, mach_task_self(), 0, &g_conn);
    IOObjectRelease(svc);
    g_state = (kr == KERN_SUCCESS) ? 1 : -1;
    return g_state == 1;
}

static int smc_call(SMCParam *in, SMCParam *out) {
    size_t outSize = sizeof(SMCParam);
    kern_return_t kr = IOConnectCallStructMethod(g_conn, KERNEL_INDEX_SMC, in, sizeof(SMCParam), out, &outSize);
    return kr == KERN_SUCCESS && out->result == 0;
}

static int key_info(uint32_t key, SMCKeyInfo *info, int use_cache) {
    if (use_cache) {
        for (int i = 0; i < g_cache_count; i++) {
            if (g_cache[i].key == key) { *info = g_cache[i].info; return 1; }
        }
    }
    SMCParam in, out;
    memset(&in, 0, sizeof in);
    memset(&out, 0, sizeof out);
    in.key = key;
    in.data8 = SMC_CMD_READ_KEYINFO;
    if (!smc_call(&in, &out)) return 0;
    *info = out.keyInfo;
    if (use_cache && g_cache_count < CACHE_SIZE) {
        g_cache[g_cache_count].key = key;
        g_cache[g_cache_count].info = out.keyInfo;
        g_cache_count++;
    }
    return 1;
}

int pulse_smc_read(const char *key, double *outv) {
    if (!pulse_smc_open() || strlen(key) != 4) return 0;
    uint32_t k = fourcc(key);
    SMCKeyInfo info;
    if (!key_info(k, &info, 1)) return 0;

    SMCParam in, out;
    memset(&in, 0, sizeof in);
    memset(&out, 0, sizeof out);
    in.key = k;
    in.keyInfo.dataSize = info.dataSize;
    in.data8 = SMC_CMD_READ_BYTES;
    if (!smc_call(&in, &out)) return 0;

    char type[5];
    unfourcc(info.dataType, type);
    const uint8_t *b = out.bytes;
    uint32_t n = info.dataSize;

    if (!strcmp(type, "flt ") && n == 4) { float f; memcpy(&f, b, 4); *outv = f; return 1; }
    if (!strcmp(type, "ui8 ") && n >= 1) { *outv = b[0]; return 1; }
    if (!strcmp(type, "ui16") && n >= 2) { *outv = (double)(((uint32_t)b[0] << 8) | b[1]); return 1; }
    if (!strcmp(type, "ui32") && n >= 4) {
        *outv = (double)(((uint32_t)b[0] << 24) | ((uint32_t)b[1] << 16) | ((uint32_t)b[2] << 8) | b[3]);
        return 1;
    }
    if (!strcmp(type, "sp78") && n >= 2) { *outv = (int16_t)(((uint16_t)b[0] << 8) | b[1]) / 256.0; return 1; }
    if (!strcmp(type, "fpe2") && n >= 2) { *outv = (double)((((uint32_t)b[0] << 8) | b[1]) >> 2); return 1; }
    return 0;
}

int pulse_smc_key_count(void) {
    double v = 0;
    return pulse_smc_read("#KEY", &v) ? (int)v : 0;
}

int pulse_smc_key_at(int index, char out_key[5], char out_type[5]) {
    if (!pulse_smc_open()) return 0;
    SMCParam in, out;
    memset(&in, 0, sizeof in);
    memset(&out, 0, sizeof out);
    in.data8 = SMC_CMD_READ_INDEX;
    in.data32 = (uint32_t)index;
    if (!smc_call(&in, &out)) return 0;
    unfourcc(out.key, out_key);
    SMCKeyInfo info;
    if (!key_info(out.key, &info, 0)) return 0;
    unfourcc(info.dataType, out_type);
    return 1;
}
