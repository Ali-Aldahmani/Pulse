// Network byte counters and per-process usage.

#include "CPulse.h"
#include <libproc.h>
#include <mach/mach_time.h>
#include <net/if.h>
#include <net/route.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/sysctl.h>

int pulse_net_bytes(uint64_t *in_bytes, uint64_t *out_bytes) {
    int mib[] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0};
    static char *buf;
    static size_t cap;

    size_t len = 0;
    if (sysctl(mib, 6, NULL, &len, NULL, 0) < 0) return 0;
    if (len > cap) {
        free(buf);
        cap = len * 2;
        buf = malloc(cap);
        if (!buf) { cap = 0; return 0; }
    }
    len = cap;
    if (sysctl(mib, 6, buf, &len, NULL, 0) < 0) return 0;

    uint64_t ib = 0, ob = 0;
    for (char *p = buf; p < buf + len;) {
        struct if_msghdr *ifm = (struct if_msghdr *)p;
        if (ifm->ifm_msglen == 0) break;
        if (ifm->ifm_type == RTM_IFINFO2) {
            struct if_msghdr2 *m2 = (struct if_msghdr2 *)ifm;
            if ((m2->ifm_flags & IFF_UP) && !(m2->ifm_flags & IFF_LOOPBACK)) {
                ib += m2->ifm_data.ifi_ibytes;
                ob += m2->ifm_data.ifi_obytes;
            }
        }
        p += ifm->ifm_msglen;
    }
    *in_bytes = ib;
    *out_bytes = ob;
    return 1;
}

int pulse_proc_list(int *pids, int max) {
    int n = proc_listallpids(pids, max * (int)sizeof(int));
    if (n < 0) return 0;
    return n > max ? max : n;
}

int pulse_proc_usage(int pid, uint64_t *cpu_ns, uint64_t *footprint) {
    static double tb;
    if (tb == 0) {
        mach_timebase_info_data_t info;
        mach_timebase_info(&info);
        tb = (double)info.numer / (double)info.denom;
    }
    struct rusage_info_v4 ri;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&ri) != 0) return 0;
    // On Apple Silicon these times are in mach absolute time units.
    *cpu_ns = (uint64_t)((double)(ri.ri_user_time + ri.ri_system_time) * tb);
    *footprint = ri.ri_phys_footprint;
    return 1;
}

int pulse_proc_path(int pid, char *buf, int size) {
    return proc_pidpath(pid, buf, (uint32_t)size);
}

int pulse_proc_name(int pid, char *buf, int size) {
    return proc_name(pid, buf, (uint32_t)size);
}
