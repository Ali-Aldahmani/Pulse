// CPU / GPU / ANE / DRAM power from the private IOReport "Energy Model" channels.
// libIOReport ships with macOS; its functions are not in public headers.

#include "CPulse.h"
#include <CoreFoundation/CoreFoundation.h>
#include <string.h>
#include <time.h>

typedef struct IOReportSubscription *IOReportSubscriptionRef;

extern CFMutableDictionaryRef IOReportCopyChannelsInGroup(CFStringRef group, CFStringRef subgroup,
                                                          uint64_t a, uint64_t b, uint64_t c);
extern IOReportSubscriptionRef IOReportCreateSubscription(void *a, CFMutableDictionaryRef desired,
                                                          CFMutableDictionaryRef *subbed,
                                                          uint64_t channel_id, CFTypeRef b);
extern CFDictionaryRef IOReportCreateSamples(IOReportSubscriptionRef sub, CFMutableDictionaryRef channels, CFTypeRef a);
extern CFDictionaryRef IOReportCreateSamplesDelta(CFDictionaryRef prev, CFDictionaryRef cur, CFTypeRef a);
extern CFStringRef IOReportChannelGetChannelName(CFDictionaryRef item);
extern CFStringRef IOReportChannelGetUnitLabel(CFDictionaryRef item);
extern int64_t IOReportSimpleGetIntegerValue(CFDictionaryRef item, int32_t idx);

static int g_inited;
static CFMutableDictionaryRef g_desired;
static IOReportSubscriptionRef g_sub;
static CFMutableDictionaryRef g_channels;
static CFDictionaryRef g_prev;
static uint64_t g_prev_ns;

static int ends_with(const char *s, const char *suffix);
static int wanted_channel(const char *name);

/// Keeps only the channels we report, so each sample copies far less data.
static void filter_channels(CFMutableDictionaryRef desired) {
    CFArrayRef items = CFDictionaryGetValue(desired, CFSTR("IOReportChannels"));
    if (!items || CFGetTypeID(items) != CFArrayGetTypeID()) return;
    CFMutableArrayRef kept = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    CFIndex n = CFArrayGetCount(items);
    for (CFIndex i = 0; i < n; i++) {
        CFDictionaryRef item = CFArrayGetValueAtIndex(items, i);
        CFStringRef nameRef = IOReportChannelGetChannelName(item);
        char name[128] = {0};
        if (nameRef && CFStringGetCString(nameRef, name, sizeof name, kCFStringEncodingUTF8) && wanted_channel(name))
            CFArrayAppendValue(kept, item);
    }
    if (CFArrayGetCount(kept) > 0) CFDictionarySetValue(desired, CFSTR("IOReportChannels"), kept);
    CFRelease(kept);
}

static void power_init(void) {
    g_inited = 1;
    g_desired = IOReportCopyChannelsInGroup(CFSTR("Energy Model"), NULL, 0, 0, 0);
    if (!g_desired) return;
    filter_channels(g_desired);
    CFMutableDictionaryRef subbed = NULL;
    g_sub = IOReportCreateSubscription(NULL, g_desired, &subbed, 0, NULL);
    g_channels = subbed;
}

static double unit_scale(CFStringRef unit) {
    char u[8] = {0};
    if (!unit || !CFStringGetCString(unit, u, sizeof u, kCFStringEncodingUTF8)) return 0;
    if (!strcmp(u, "mJ")) return 1e-3;
    if (!strcmp(u, "uJ")) return 1e-6;
    if (!strcmp(u, "nJ")) return 1e-9;
    return 0;
}

static int ends_with(const char *s, const char *suffix) {
    size_t a = strlen(s), b = strlen(suffix);
    return a >= b && !strcmp(s + a - b, suffix);
}

static int wanted_channel(const char *name) {
    return ends_with(name, "CPU Energy") || !strcmp(name, "GPU Energy") ||
           !strncmp(name, "ANE", 3) || !strncmp(name, "DRAM", 4);
}

int pulse_power_sample(PulsePower *out) {
    if (!g_inited) power_init();
    if (!g_sub || !g_channels) return 0;

    CFDictionaryRef cur = IOReportCreateSamples(g_sub, g_channels, NULL);
    if (!cur) return 0;
    uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);

    int ok = 0;
    if (g_prev) {
        double dt = (double)(now - g_prev_ns) / 1e9;
        // After a long pause the average would be stale: just take a new baseline.
        if (dt > 0.05 && dt < 10) {
            CFDictionaryRef delta = IOReportCreateSamplesDelta(g_prev, cur, NULL);
            if (delta) {
                CFArrayRef items = CFDictionaryGetValue(delta, CFSTR("IOReportChannels"));
                memset(out, 0, sizeof *out);
                if (items && CFGetTypeID(items) == CFArrayGetTypeID()) {
                    CFIndex n = CFArrayGetCount(items);
                    for (CFIndex i = 0; i < n; i++) {
                        CFDictionaryRef item = CFArrayGetValueAtIndex(items, i);
                        CFStringRef nameRef = IOReportChannelGetChannelName(item);
                        char name[128] = {0};
                        if (!nameRef || !CFStringGetCString(nameRef, name, sizeof name, kCFStringEncodingUTF8)) continue;
                        double joules = (double)IOReportSimpleGetIntegerValue(item, 0) *
                                        unit_scale(IOReportChannelGetUnitLabel(item));
                        double watts = joules / dt;
                        if (ends_with(name, "CPU Energy")) out->cpu_w += watts;
                        else if (!strcmp(name, "GPU Energy")) out->gpu_w += watts;
                        else if (!strncmp(name, "ANE", 3)) out->ane_w += watts;
                        else if (!strncmp(name, "DRAM", 4)) out->dram_w += watts;
                    }
                }
                CFRelease(delta);
                ok = 1;
            }
        }
        CFRelease(g_prev);
    }
    g_prev = cur;
    g_prev_ns = now;
    return ok;
}
