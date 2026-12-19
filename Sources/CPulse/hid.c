// Temperature sensors through the private IOHIDEventSystemClient API.
// These symbols are exported by IOKit.framework but are not in the public headers.

#include "CPulse.h"
#include <CoreFoundation/CoreFoundation.h>
#include <stdlib.h>
#include <string.h>

typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEvent *IOHIDEventRef;

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef match);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef client);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef property);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service, int64_t type, int32_t options, int64_t timestamp);
extern double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);

#define kIOHIDEventTypeTemperature 15
#define IOHIDEventFieldBase(type) ((type) << 16)

static int g_inited;
static IOHIDEventSystemClientRef g_client;
static CFArrayRef g_services;
static int g_count;
static char (*g_names)[64];
static int *g_kinds;

static int classify(const char *name) {
    if (strstr(name, "ACC MTR Temp")) return PULSE_SENSOR_CPU;
    if (strstr(name, "GPU MTR Temp")) return PULSE_SENSOR_GPU;
    if (strstr(name, "tdie")) return PULSE_SENSOR_SOC;
    return PULSE_SENSOR_OTHER;
}

static void hid_init(void) {
    g_inited = 1;
    g_client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (!g_client) return;

    int page = 0xff00, usage = 5;
    CFNumberRef p = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &page);
    CFNumberRef u = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);
    const void *keys[] = {CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage")};
    const void *vals[] = {p, u};
    CFDictionaryRef match = CFDictionaryCreate(kCFAllocatorDefault, keys, vals, 2,
                                               &kCFTypeDictionaryKeyCallBacks,
                                               &kCFTypeDictionaryValueCallBacks);
    IOHIDEventSystemClientSetMatching(g_client, match);
    CFRelease(match);
    CFRelease(p);
    CFRelease(u);

    g_services = IOHIDEventSystemClientCopyServices(g_client);
    if (!g_services) return;
    g_count = (int)CFArrayGetCount(g_services);
    g_names = calloc((size_t)g_count, 64);
    g_kinds = calloc((size_t)g_count, sizeof(int));
    if (!g_names || !g_kinds) { g_count = 0; return; }

    for (int i = 0; i < g_count; i++) {
        IOHIDServiceClientRef s = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(g_services, i);
        CFTypeRef name = IOHIDServiceClientCopyProperty(s, CFSTR("Product"));
        if (name && CFGetTypeID(name) == CFStringGetTypeID()) {
            CFStringGetCString((CFStringRef)name, g_names[i], 64, kCFStringEncodingUTF8);
            g_kinds[i] = classify(g_names[i]);
        }
        if (name) CFRelease(name);
    }
}

int pulse_hid_temperatures(PulseSensor *out, int max, int kind_mask) {
    if (!g_inited) hid_init();
    int k = 0;
    for (int i = 0; i < g_count && k < max; i++) {
        if (!g_names[i][0]) continue;
        if (!(kind_mask & (1 << g_kinds[i]))) continue;
        IOHIDServiceClientRef s = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(g_services, i);
        IOHIDEventRef ev = IOHIDServiceClientCopyEvent(s, kIOHIDEventTypeTemperature, 0, 0);
        if (!ev) continue;
        double v = IOHIDEventGetFloatValue(ev, IOHIDEventFieldBase(kIOHIDEventTypeTemperature));
        CFRelease((CFTypeRef)ev);
        if (v > 0 && v < 150) {
            memcpy(out[k].name, g_names[i], 64);
            out[k].value = v;
            out[k].kind = g_kinds[i];
            k++;
        }
    }
    return k;
}
