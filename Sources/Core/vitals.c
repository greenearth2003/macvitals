// System samplers. Everything here works as a normal user: no sudo, no kernel extension.
//
//   temperatures, total power   AppleSMC (read-only)
//   GPU power, CPU frequency    IOReport (private library, weakly linked)
//   CPU / memory / network      Mach and sysctl
//   GPU load, disk, battery     IORegistry, also for the GPU time of each process
//   processes                   libproc for those of this user, /bin/ps (setuid root) for the others

#include "vitals.h"

#include "ioreport.h"
#include "ports.h"
#include "smc.h"
#include "storage.h"

#include <IOKit/IOKitLib.h>
#include <IOKit/ps/IOPSKeys.h>
#include <IOKit/ps/IOPowerSources.h>
#include <errno.h>
#include <libproc.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <math.h>
#include <net/if.h>
#include <net/if_dl.h>
#include <net/route.h>
#include <notify.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/socket.h>
#include <sys/sysctl.h>
#include <unistd.h>

double now_s(void) { return clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1e9; }

Sensor sensors[T_COUNT] = {
    [T_PCPU] = {.name = "CPU P", .warn = 80, .crit = 95, .now = NONE, .max = NONE},
    [T_ECPU] = {.name = "CPU E", .warn = 80, .crit = 95, .now = NONE, .max = NONE},
    [T_HOT]  = {.name = "Hotspot", .warn = 100, .crit = 110, .now = NONE, .max = NONE},
    [T_GPU]  = {.name = "GPU", .warn = 80, .crit = 95, .now = NONE, .max = NONE},
    [T_SOC]  = {.name = "SoC", .keys = "TPD0 TPD1 TPD2 TPD3 TPD4 TPD5 TPD6 TPD7 TPD8 TPD9", .warn = 75, .crit = 90, .now = NONE, .max = NONE},
    [T_SSD]  = {.name = "SSD", .keys = "TH0x", .warn = 60, .crit = 75, .now = NONE, .max = NONE},
    [T_BATT] = {.name = "Battery", .keys = "TB0T TB1T TB2T", .warn = 38, .crit = 45, .now = NONE, .max = NONE},
};

// SMC keys are undocumented and differ per chip. The table is based on the one in the Stats project
// (github.com/exelban/stats, see THIRD_PARTY_NOTICES.md). Only M4, M5 and the CPU keys
// of a MacBook Air M2 were checked on real hardware.
// Keys a machine does not have are skipped. The last entry that a chip's name starts with counts.
static const struct { const char *chip, *pcpu, *ecpu, *gpu; } CHIP_KEYS[] = {
    {"Apple M1", "Tp01 Tp05 Tp0D Tp0H Tp0L Tp0P Tp0X Tp0b", "Tp09 Tp0T", "Tg05 Tg0D Tg0L Tg0T"},
    {"Apple M2", "Tp01 Tp05 Tp09 Tp0D Tp0X Tp0b Tp0f Tp0j", "Tp1h Tp1t Tp1p Tp1l Te05", "Tg0f Tg0j"},
    {"Apple M3", "Tf04 Tf09 Tf0A Tf0B Tf0D Tf0E Tf44 Tf49 Tf4A Tf4B Tf4D Tf4E", "Te05 Te0L Te0P Te0S", "Tf14 Tf18 Tf19 Tf1A Tf24 Tf28 Tf29 Tf2A"},
    {"Apple M4", "Tp01 Tp05 Tp09 Tp0D Tp0V Tp0Y Tp0b Tp0e", "Te05 Te09 Te0H Te0S", "Tg0G Tg0H Tg0K Tg0L Tg0d Tg0e Tg0j Tg0k Tg1U Tg1k"},
    // Two sensors on each of the four super cores. The Te keys follow the load of the efficiency cores.
    {"Apple M5", "Tp00 Tp04 Tp0C Tp0G Tp0O Tp0R Tp0X Tp0a", "Te04 Te08 Te0C Te0R", "Tg0U Tg0X Tg0d Tg0g Tg0j Tg1Y Tg1c Tg1g"},
    // With the space, this is M5 Pro and Max: more super cores, and performance cores instead of efficiency cores.
    {"Apple M5 ", "Tp00 Tp04 Tp08 Tp0C Tp0G Tp0K", "Tp0O Tp0R Tp0U Tp0X Tp0a Tp0d Tp0g Tp0j Tp0m Tp0p Tp0u Tp0y", "Tg0U Tg0X Tg0d Tg0g Tg0j Tg1Y Tg1c Tg1g"},
    {"Apple M6", "Tp0j Tp0g Tp09 Tp07", "Te07 Te08 Te09 Te0c Te0h Te0i", "Tg1e Tg0d Tg0c Tg0b Tg1c Tg1d Tg07 Tg1f Tg09 Tg0a Tg1g"},
    {"Apple A18 Pro", "Tp05 Tp0D", "Te05 Te0S", "Tg05 Tg0D Tg0L Tg0e"},  // MacBook Neo
};

static void choose_sensor_keys(void) {
    for (size_t i = 0; i < sizeof CHIP_KEYS / sizeof *CHIP_KEYS; i++) {
        if (strncmp(vitals.chip, CHIP_KEYS[i].chip, strlen(CHIP_KEYS[i].chip))) continue;
        sensors[T_PCPU].keys = CHIP_KEYS[i].pcpu;
        sensors[T_ECPU].keys = CHIP_KEYS[i].ecpu;
        sensors[T_GPU].keys = CHIP_KEYS[i].gpu;
    }
}

// A sleeping GPU or CPU cluster reports about 0 or below.
static bool plausible(double temp) { return temp > 10 && temp < 130; }

// Average of the "PMU tdie" HID sensors: works on every Apple Silicon chip, so it stands in
// for the SoC temperature where the SMC keys above are missing. Raises `top` to the hottest of them.
typedef struct __IOHIDEvent *HIDEvent;
typedef struct __IOHIDServiceClient *HIDService;
typedef struct __IOHIDEventSystemClient *HIDClient;
extern HIDClient IOHIDEventSystemClientCreate(CFAllocatorRef);
extern int IOHIDEventSystemClientSetMatching(HIDClient, CFDictionaryRef);
extern CFArrayRef IOHIDEventSystemClientCopyServices(HIDClient);
extern HIDEvent IOHIDServiceClientCopyEvent(HIDService, int64_t, int32_t, int64_t);
extern CFTypeRef IOHIDServiceClientCopyProperty(HIDService, CFStringRef);
extern double IOHIDEventGetFloatValue(HIDEvent, int32_t);

static double hid_die_temp(double *top) {
    static HIDClient client;
    if (!client) {
        int page = 0xff00, usage = 5;  // Apple vendor page, temperature sensor
        CFNumberRef p = CFNumberCreate(NULL, kCFNumberIntType, &page), u = CFNumberCreate(NULL, kCFNumberIntType, &usage);
        const void *keys[] = {CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage")}, *values[] = {p, u};
        CFDictionaryRef match = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        client = IOHIDEventSystemClientCreate(NULL);
        if (client) IOHIDEventSystemClientSetMatching(client, match);
        CFRelease(match), CFRelease(p), CFRelease(u);
    }
    CFArrayRef list = client ? IOHIDEventSystemClientCopyServices(client) : NULL;
    double sum = 0;
    int n = 0;
    for (CFIndex i = 0; list && i < CFArrayGetCount(list); i++) {
        HIDService service = (HIDService)CFArrayGetValueAtIndex(list, i);
        CFStringRef name = IOHIDServiceClientCopyProperty(service, CFSTR("Product"));
        if (name && CFStringFind(name, CFSTR("tdie"), 0).location != kCFNotFound) {
            HIDEvent event = IOHIDServiceClientCopyEvent(service, 15, 0, 0);
            double v = event ? IOHIDEventGetFloatValue(event, 15 << 16) : 0;
            if (plausible(v)) sum += v, n++, *top = fmax(*top, v);
            if (event) CFRelease(event);
        }
        if (name) CFRelease(name);
    }
    if (list) CFRelease(list);
    return n ? sum / n : NONE;
}

// Without a reading, the last one is kept for a while: parts of the chip sleep.
#define STALE_AFTER 30

static void keep_temp(Sensor *s, double temp, double t) {
    s->stale = temp < 0;
    if (!s->stale) s->now = temp, s->seen = t;
    else if (t - s->seen > STALE_AFTER) s->now = NONE;
    if (s->now > s->max) s->max = s->now;
}

// The hottest point of the chip. `top` is the hottest of the sensors that were read one by one.
static double hottest_point(double top) {
    double v;
    // On an M4 this is the hottest of all CPU and GPU sensors, also those not in the table above.
    if (smc_float(smc_code("TCMz"), &v) && plausible(v)) return v;
    // On an M5 this is the hottest of the CPU, GPU and Neural Engine by the chip's own estimate, a few degrees
    // above any single sensor. On an M4 it is lower than those, so it only counts where it is higher.
    if (smc_float(smc_code("TVD0"), &v) && plausible(v)) top = fmax(top, v);
    return top > 0 ? top : NONE;
}

static void sample_temps(int what) {
    double t = now_s(), top = 0;
    for (int i = 0; i < T_COUNT; i++) {
        bool wanted = what & S_TEMPS || (i == T_BATT && what & S_TEMP_BATT)
                   || (what & S_TEMP_CPU && (i == T_PCPU || (i == T_SOC && sensors[T_PCPU].now < 0)));
        if (!wanted || i == T_HOT) continue;
        Sensor *s = &sensors[i];
        double sum = 0, hottest = 0, v;
        int n = 0;
        for (const char *k = s->keys ? s->keys : ""; *k; k += k[4] ? 5 : 4)
            if (smc_float(smc_code(k), &v) && plausible(v)) sum += v, n++, hottest = fmax(hottest, v);
        if (!n && i == T_SOC && (v = hid_die_temp(&hottest)) > 0) sum = v, n = 1;
        if (i != T_SSD && i != T_BATT) top = fmax(top, hottest);
        keep_temp(s, n ? sum / n : NONE, t);
    }
    if (what & S_TEMPS) keep_temp(&sensors[T_HOT], hottest_point(top), t);
}

// ---------------------------------------------------------------- state

Vitals vitals;
Proc procs[MAX_PROCS];
int nprocs;
static bool sort_mem;

double vitals_core(int i) { return i >= 0 && i < vitals.cores ? vitals.core[i] : 0; }
const char *vitals_core_name(int i) { return i >= 0 && i < MAX_CORES ? vitals.core_name[i] : ""; }
double vitals_gpu_clock(int i) { return i >= 0 && i < vitals.gpu_clocks ? vitals.gpu_clock[i] : 0; }
double vitals_gpu_share(int i) { return i >= 0 && i < vitals.gpu_clocks ? vitals.gpu_share[i] : 0; }
const char *vitals_slow_name(void) { return vitals.slow_name; }
const char *vitals_fast_name(void) { return vitals.fast_name; }
const char *vitals_proc_name(int i) { return procs[i].name; }
const char *vitals_chip(void) { return vitals.chip; }
const char *vitals_model(void) { return vitals.model; }
const char *vitals_os(void) { return vitals.os; }

// ---------------------------------------------------------------- IOReport

static IOReportSub report;
static CFMutableDictionaryRef report_channels;
static CFDictionaryRef report_last;
static double report_time;
static uint32_t freq_e[32], freq_p[32], freq_gpu[32];  // kHz per performance state

static void cstr(CFStringRef s, char *buf, size_t n) {
    buf[0] = 0;
    if (s) CFStringGetCString(s, buf, (CFIndex)n, kCFStringEncodingUTF8);
}

static void load_freq_table(io_service_t pmgr, CFStringRef key, uint32_t out[32]) {
    if (out[0] || out[1]) return;
    CFDataRef data = IORegistryEntryCreateCFProperty(pmgr, key, NULL, 0);
    if (!data) return;
    if (CFGetTypeID(data) == CFDataGetTypeID()) {
        const uint8_t *p = CFDataGetBytePtr(data);
        for (int i = 0; i < 32 && (i + 1) * 8 <= CFDataGetLength(data); i++) {
            memcpy(&out[i], p + i * 8, 4);
            if (out[i] > 100000000) out[i] /= 1000;  // Hz before M4, kHz since
        }
    }
    CFRelease(data);
}

static double highest(const uint32_t table[32]) {
    uint32_t top = 0;
    for (int i = 0; i < 32; i++) if (table[i] > top) top = table[i];
    return top ? top / 1e6 : NONE;
}

typedef enum { CHANNEL_NONE, CHANNEL_GPU, CHANNEL_GPU_CLOCK, CHANNEL_ECPU, CHANNEL_PCPU } Channel;

// Cores are called ECPU0, PACC0_PCPU0 or DIE_1_PCPU1_CPU0, depending on the chip. The middle tier of newer chips (MCPU)
// is left out: which frequency table it uses is not known for all of them.
static Channel channel_kind(const char *name, bool energy) {
    if (energy) return strcmp(name, "GPU Energy") ? CHANNEL_NONE : CHANNEL_GPU;
    if (!strcmp(name, "GPUPH")) return CHANNEL_GPU_CLOCK;
    return strstr(name, "PCPU") ? CHANNEL_PCPU : strstr(name, "ECPU") ? CHANNEL_ECPU : CHANNEL_NONE;
}

static void keep_channels(CFDictionaryRef group, bool energy, CFMutableArrayRef kept) {
    CFArrayRef list = CFDictionaryGetValue(group, CFSTR("IOReportChannels"));
    for (CFIndex i = 0; list && i < CFArrayGetCount(list); i++) {
        CFDictionaryRef ch = CFArrayGetValueAtIndex(list, i);
        char name[64];
        cstr(IOReportChannelGetChannelName(ch), name, sizeof name);
        if (channel_kind(name, energy)) CFArrayAppendValue(kept, ch);
    }
}

// The table starts with a zero for "off". P1 is the clock speed after it.
static void list_gpu_clocks(void) {
    vitals.gpu_clocks = 0;
    for (int i = 0; i < 32; i++) if (freq_gpu[i]) vitals.gpu_clock[vitals.gpu_clocks++] = freq_gpu[i] / 1e6;
}

static void report_open(void) {
    if (!IOReportCopyChannelsInGroup || !IOReportCreateSubscription) return;
    CFDictionaryRef energy = IOReportCopyChannelsInGroup(CFSTR("Energy Model"), NULL, 0, 0, 0);
    CFDictionaryRef cores = IOReportCopyChannelsInGroup(CFSTR("CPU Stats"), CFSTR("CPU Core Performance States"), 0, 0, 0);
    CFDictionaryRef gpu = IOReportCopyChannelsInGroup(CFSTR("GPU Stats"), CFSTR("GPU Performance States"), 0, 0, 0);
    if (energy && cores) {
        // Every sample copies all channels of the subscription, and the energy group alone has more than a hundred.
        CFMutableArrayRef kept = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
        keep_channels(energy, true, kept);
        keep_channels(cores, false, kept);
        if (gpu) keep_channels(gpu, false, kept);
        CFMutableDictionaryRef wanted = CFDictionaryCreateMutableCopy(NULL, 0, energy);
        CFDictionarySetValue(wanted, CFSTR("IOReportChannels"), kept);
        if (CFArrayGetCount(kept)) report = IOReportCreateSubscription(NULL, wanted, &report_channels, 0, NULL);
        CFRelease(wanted);
        CFRelease(kept);
    }
    if (energy) CFRelease(energy);
    if (cores) CFRelease(cores);
    if (gpu) CFRelease(gpu);

    io_iterator_t it;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleARMIODevice"), &it)) return;
    for (io_service_t e; (e = IOIteratorNext(it)); IOObjectRelease(e)) {
        io_name_t name;
        if (IORegistryEntryGetName(e, name) || (strcmp(name, "pmgr") && strcmp(name, "pmgr-child"))) continue;
        load_freq_table(e, CFSTR("voltage-states1-sram"), freq_e);
        load_freq_table(e, CFSTR("voltage-states5-sram"), freq_p);
        load_freq_table(e, CFSTR("voltage-states9"), freq_gpu);
    }
    IOObjectRelease(it);
    vitals.max_e = highest(freq_e), vitals.max_p = highest(freq_p);
    list_gpu_clocks();
}

// What a channel means does not change, and working it out takes longer than reading it.
typedef struct { char name[64]; Channel kind; double scale; int states; uint32_t khz[64]; int gpu_state[64]; } KnownChannel;

// 0 while the GPU is off, or the number of its clock speed, counted from 1. States are called OFF, P1, P2 and so on.
static int gpu_state(const char *name) {
    int v;
    return sscanf(name, "P%d", &v) == 1 && v > 0 ? v : 0;
}

// `spent` is the time in each state: 0 is off, the rest are the clock speeds.
static void sum_up_gpu(const double spent[64]) {
    double total = 0, active = 0, weighted = 0;
    for (int i = 0; i < 64; i++) total += spent[i];
    memset(vitals.gpu_share, 0, sizeof vitals.gpu_share);
    vitals.gpu_ghz = NONE, vitals.gpu_off = total > 0 ? spent[0] / total : 1;
    for (int i = 0; i < vitals.gpu_clocks && total > 0; i++) {
        vitals.gpu_share[i] = spent[i + 1] / total;
        active += spent[i + 1];
        weighted += spent[i + 1] * vitals.gpu_clock[i];
    }
    if (active > 0) vitals.gpu_ghz = weighted / active;
    // The registry measures over a time of its own, which says something else whenever the load changes.
    if (total > 0 && vitals.gpu_clocks) vitals.gpu = 1 - vitals.gpu_off;
}

static const KnownChannel *know_channel(CFDictionaryRef ch, CFIndex i) {
    static KnownChannel known[MAX_CORES + 2], spare;
    KnownChannel *k = i < MAX_CORES + 2 ? &known[i] : &spare;
    char name[64], text[32];
    cstr(IOReportChannelGetChannelName(ch), name, sizeof name);
    if (name[0] && !strcmp(k->name, name)) return k;
    *k = (KnownChannel){.kind = channel_kind(name, strstr(name, "Energy") != NULL)};
    strlcpy(k->name, name, sizeof k->name);
    if (k->kind == CHANNEL_GPU) {
        cstr(IOReportChannelGetUnitLabel(ch), text, sizeof text);
        k->scale = text[0] == 'n' ? 1e-9 : text[0] == 'u' ? 1e-6 : 1e-3;
        return k;
    }
    const uint32_t *table = k->kind == CHANNEL_PCPU ? freq_p : freq_e;
    int states = k->kind ? IOReportStateGetCount(ch) : 0;
    for (k->states = 0; k->states < states && k->states < 64; k->states++) {
        int v;
        cstr(IOReportStateGetNameForIndex(ch, k->states), text, sizeof text);
        if (k->kind == CHANNEL_GPU_CLOCK) k->gpu_state[k->states] = gpu_state(text);
        else if (sscanf(text, "V%d", &v) == 1 && v >= 0 && v < 32) k->khz[k->states] = table[v];
    }
    return k;
}

static void sample_report(void) {
    vitals.gpu_w = vitals.ghz_e = vitals.ghz_p = vitals.gpu_ghz = NONE;
    if (!report) return;
    CFDictionaryRef cur = IOReportCreateSamples(report, report_channels, NULL);
    if (!cur) return;
    double t = now_s(), dt = t - report_time;
    CFDictionaryRef delta = report_last ? IOReportCreateSamplesDelta(report_last, cur, NULL) : NULL;
    if (report_last) CFRelease(report_last);
    report_last = cur;
    report_time = t;
    if (!delta) return;

    double active[2] = {0}, weighted[2] = {0}, gpu[64] = {0};
    CFArrayRef list = CFDictionaryGetValue(delta, CFSTR("IOReportChannels"));
    for (CFIndex i = 0; list && i < CFArrayGetCount(list); i++) {
        CFDictionaryRef ch = CFArrayGetValueAtIndex(list, i);
        const KnownChannel *known = know_channel(ch, i);
        if (known->kind == CHANNEL_GPU) vitals.gpu_w = IOReportSimpleGetIntegerValue(ch, 0) * known->scale / dt;
        if (known->kind == CHANNEL_GPU_CLOCK)
            for (int j = 0; j < known->states; j++) gpu[known->gpu_state[j] & 63] += IOReportStateGetResidency(ch, j);
        int p = known->kind == CHANNEL_PCPU;
        for (int j = 0; j < known->states; j++) {
            if (!known->khz[j]) continue;
            double r = IOReportStateGetResidency(ch, j);
            active[p] += r;
            weighted[p] += r * known->khz[j];
        }
    }
    if (active[0] > 0) vitals.ghz_e = weighted[0] / active[0] / 1e6;
    if (active[1] > 0) vitals.ghz_p = weighted[1] / active[1] / 1e6;
    sum_up_gpu(gpu);
    CFRelease(delta);
}

// ---------------------------------------------------------------- samplers

static void sample_cpu(void) {
    static unsigned int prev[MAX_CORES][CPU_STATE_MAX];
    natural_t n;
    processor_cpu_load_info_t info;
    mach_msg_type_number_t count;
    static mach_port_t host;
    if (!host) host = mach_host_self();
    if (host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &n, (processor_info_array_t *)&info, &count)) return;
    double busy_all = 0, total_all = 0;
    vitals.cores = n < MAX_CORES ? (int)n : MAX_CORES;
    for (int i = 0; i < vitals.cores; i++) {
        double total = 0, idle = 0;
        for (int s = 0; s < CPU_STATE_MAX; s++) {
            double d = (unsigned int)(info[i].cpu_ticks[s] - prev[i][s]);
            prev[i][s] = info[i].cpu_ticks[s];
            total += d;
            if (s == CPU_STATE_IDLE) idle = d;
        }
        vitals.core[i] = total > 0 ? 1 - idle / total : 0;
        busy_all += total - idle;
        total_all += total;
    }
    vitals.cpu = total_all > 0 ? busy_all / total_all : 0;
    vm_deallocate(mach_task_self(), (vm_address_t)info, count * sizeof(integer_t));
    getloadavg(vitals.load, 3);
}

static void sample_mem(void) {
    static mach_port_t host;
    if (!host) host = mach_host_self();
    vm_statistics64_data_t vm;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    if (!host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &count)) {
        double pg = vm_kernel_page_size;
        vitals.mem_app = ((double)vm.internal_page_count - vm.purgeable_count) * pg;
        vitals.mem_wired = vm.wire_count * pg;
        vitals.mem_comp = vm.compressor_page_count * pg;
        vitals.mem_cache = ((double)vm.external_page_count + vm.purgeable_count) * pg;
    }
    struct xsw_usage sw;
    size_t len = sizeof sw;
    if (!sysctlbyname("vm.swapusage", &sw, &len, NULL, 0)) vitals.swap_used = sw.xsu_used, vitals.swap_total = sw.xsu_total;
    len = sizeof vitals.mem_pressure;
    sysctlbyname("kern.memorystatus_vm_pressure_level", &vitals.mem_pressure, &len, NULL, 0);
}

// Seconds since the previous call with the same `last`, or 0 the first time.
static double since(double *last) {
    double t = now_s(), dt = *last ? t - *last : 0;
    *last = t;
    return dt;
}

static double rate(double cur, double *prev, double dt) {
    double r = dt > 0 && cur >= *prev ? (cur - *prev) / dt : 0;
    *prev = cur;
    return r;
}

// The name comes along with the counters. Asking for it with if_indextoname lists every interface again, each time.
static bool is_ethernet_or_wifi(const struct if_msghdr2 *m) {
    const struct sockaddr_dl *dl = (const struct sockaddr_dl *)(m + 1);
    // en* only: VPN tunnels and bridges would count the same bytes twice.
    return m->ifm_type == RTM_IFINFO2 && m->ifm_addrs & RTA_IFP && dl->sdl_family == AF_LINK && dl->sdl_nlen > 2 && !strncmp(dl->sdl_data, "en", 2);
}

static void sample_net(void) {
    static double prev_in, prev_out, last;
    static char *buf;
    static size_t room;
    double dt = since(&last);
    int mib[] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0};
    size_t len = room;
    if (!buf || sysctl(mib, 6, buf, &len, NULL, 0)) {  // the first time, or there are more interfaces than before
        if (sysctl(mib, 6, NULL, &len, NULL, 0)) return;
        free(buf);
        room = len += 4096;  // more may appear between the two calls
        buf = malloc(room);
        if (!buf || sysctl(mib, 6, buf, &len, NULL, 0)) return;
    }
    double in = 0, out = 0;
    for (char *p = buf; p < buf + len && ((struct if_msghdr *)p)->ifm_msglen; p += ((struct if_msghdr *)p)->ifm_msglen) {
        struct if_msghdr2 *m = (struct if_msghdr2 *)p;
        if (!is_ethernet_or_wifi(m)) continue;
        in += m->ifm_data.ifi_ibytes;
        out += m->ifm_data.ifi_obytes;
    }
    vitals.net_in = rate(in, &prev_in, dt);
    vitals.net_out = rate(out, &prev_out, dt);
}

static bool to_num(CFTypeRef v, int64_t *out) {
    if (!v) return false;
    if (CFGetTypeID(v) == CFBooleanGetTypeID()) return *out = CFBooleanGetValue(v), true;
    return CFGetTypeID(v) == CFNumberGetTypeID() && CFNumberGetValue(v, kCFNumberSInt64Type, out);
}

bool dict_num(CFDictionaryRef d, CFStringRef key, int64_t *out) {
    return d && CFGetTypeID(d) == CFDictionaryGetTypeID() && to_num(CFDictionaryGetValue(d, key), out);
}

static bool registry_num(io_registry_entry_t e, CFStringRef key, int64_t *out) {
    CFTypeRef v = IORegistryEntryCreateCFProperty(e, key, NULL, 0);
    bool ok = to_num(v, out);
    if (v) CFRelease(v);
    return ok;
}

static void sample_disk(void) {
    static double prev_r, prev_w, last;
    double dt = since(&last);
    // Only the drive inside. The page about ports shows the others, and a disk image would count twice.
    io_service_t drivers[4];
    double r = 0, w = 0;
    for (int i = storage_drivers(drivers, 4) - 1; i >= 0; i--) {
        CFDictionaryRef st = IORegistryEntryCreateCFProperty(drivers[i], CFSTR("Statistics"), NULL, 0);
        int64_t v;
        if (dict_num(st, CFSTR("Bytes (Read)"), &v)) r += v;
        if (dict_num(st, CFSTR("Bytes (Write)"), &v)) w += v;
        if (st) CFRelease(st);
    }
    vitals.disk_r = rate(r, &prev_r, dt);
    vitals.disk_w = rate(w, &prev_w, dt);
    struct statfs fs;
    if (!statfs("/System/Volumes/Data", &fs)) {
        vitals.fs_total = (double)fs.f_blocks * fs.f_bsize;
        vitals.fs_free = (double)fs.f_bavail * fs.f_bsize;
    }
}

static void sample_gpu(void) {
    vitals.gpu = vitals.gpu_mem = NONE;
    io_iterator_t it;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it)) return;
    for (io_service_t e; (e = IOIteratorNext(it)); IOObjectRelease(e)) {
        CFDictionaryRef st = IORegistryEntryCreateCFProperty(e, CFSTR("PerformanceStatistics"), NULL, 0);
        int64_t v;
        if (dict_num(st, CFSTR("Device Utilization %"), &v)) vitals.gpu = v / 100.0;
        if (dict_num(st, CFSTR("In use system memory"), &v)) vitals.gpu_mem = v;
        if (!vitals.gpu_cores && registry_num(e, CFSTR("gpu-core-count"), &v)) vitals.gpu_cores = (int)v;
        if (st) CFRelease(st);
    }
    IOObjectRelease(it);
}

static void sample_battery(void) {
    vitals.batt_pct = vitals.batt_min = -1;
    vitals.batt_w = 0, vitals.adapter_w = NONE, vitals.power = POWER_DIRECT;
    io_service_t e = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"));
    if (!e) return;
    // One by one: the whole entry has many times more, and takes several times as long.
    int64_t v, ma, mv;
    if (registry_num(e, CFSTR("CurrentCapacity"), &v)) vitals.batt_pct = (int)v;
    vitals.batt_ac = registry_num(e, CFSTR("ExternalConnected"), &v) && v;
    vitals.batt_charging = registry_num(e, CFSTR("IsCharging"), &v) && v;
    if (registry_num(e, CFSTR("Amperage"), &ma) && registry_num(e, CFSTR("Voltage"), &mv)) vitals.batt_w = ma * mv / 1e6;
    CFTypeRef telemetry = vitals.batt_ac ? IORegistryEntryCreateCFProperty(e, CFSTR("PowerTelemetryData"), NULL, 0) : NULL;
    if (dict_num(telemetry, CFSTR("SystemPowerIn"), &v) && v > 0) vitals.adapter_w = v / 1e3;
    if (telemetry) CFRelease(telemetry);
    // Plugged in does not mean running on the charger alone: a heavy load can draw on both.
    vitals.power = !vitals.batt_ac ? POWER_BATTERY : vitals.batt_w < -0.5 ? POWER_BOTH
                 : vitals.batt_charging || vitals.batt_w > 0.5 ? POWER_CHARGING : POWER_DIRECT;
    IOObjectRelease(e);

    // The registry's own TimeRemaining is unsmoothed; this is the estimate pmset and the menu bar show.
    CFTypeRef info = IOPSCopyPowerSourcesInfo();
    CFArrayRef list = info ? IOPSCopyPowerSourcesList(info) : NULL;
    for (CFIndex i = 0; list && i < CFArrayGetCount(list); i++) {
        int64_t v;
        CFDictionaryRef ps = IOPSGetPowerSourceDescription(info, CFArrayGetValueAtIndex(list, i));
        CFStringRef key = vitals.batt_charging ? CFSTR(kIOPSTimeToFullChargeKey) : CFSTR(kIOPSTimeToEmptyKey);
        if (dict_num(ps, key, &v) && v > 0) vitals.batt_min = (int)v;
    }
    if (list) CFRelease(list);
    if (info) CFRelease(info);
}

static int by_pid(const void *a, const void *b) { return ((const Proc *)a)->pid - ((const Proc *)b)->pid; }
static int by_cpu(const void *a, const void *b) {
    float x = ((const Proc *)a)->cpu, y = ((const Proc *)b)->cpu;
    return (x < y) - (x > y);
}
static int by_mem(const void *a, const void *b) {
    long x = ((const Proc *)a)->rss_kb, y = ((const Proc *)b)->rss_kb;
    return (x < y) - (x > y);
}
void vitals_sort(bool by_memory) {
    sort_mem = by_memory;
    qsort(procs, nprocs, sizeof *procs, sort_mem ? by_mem : by_cpu);
}

typedef struct { Proc list[MAX_PROCS]; int n; double at; } ProcTable;  // sorted by process id

static const Proc *find_proc(const ProcTable *t, int pid) {
    Proc key = {.pid = pid};
    return t->n ? bsearch(&key, t->list, (size_t)t->n, sizeof key, by_pid) : NULL;
}

static void keep_procs(ProcTable *t, double now) {
    memcpy(t->list, procs, (size_t)nprocs * sizeof *procs);
    t->n = nprocs, t->at = now;
}

#define GAP 30  // seconds after which the difference to an earlier reading no longer says what goes on now

// Every process, from ps. Returns whether the loads are those since the last time: without one, ps only has a decaying average.
static bool read_ps(ProcTable *all) {
    // Fixed locale: a decimal comma would break the parsing, and the C locale would escape names.
    FILE *f = popen("LC_ALL= LC_CTYPE=en_US.UTF-8 LC_NUMERIC=C /bin/ps -Axco pid=,rss=,pcpu=,time=,comm=", "r");
    if (!f) return false;
    double now = now_s(), dt = now - all->at;
    nprocs = 0;
    char line[1024];
    while (nprocs < MAX_PROCS && fgets(line, sizeof line, f)) {
        Proc *p = &procs[nprocs];
        *p = (Proc){0};
        int a = 0, b = 0, c = 0;
        if (sscanf(line, "%d %ld %f %n%*s%n %n", &p->pid, &p->rss_kb, &p->cpu, &a, &b, &c) < 3 || !c) continue;
        line[b] = 0;
        char *name = line + c;
        name[strcspn(name, "\n")] = 0;
        // time is [H:]MM:SS.cc
        for (char *s = line + a; s; s = strchr(s, ':') ? strchr(s, ':') + 1 : NULL) p->seconds = p->seconds * 60 + strtod(s, NULL);
        strlcpy(p->name, name, sizeof p->name);
        nprocs++;
    }
    pclose(f);
    qsort(procs, (size_t)nprocs, sizeof *procs, by_pid);
    for (int i = 0; dt < GAP && i < nprocs; i++) {
        const Proc *before = find_proc(all, procs[i].pid);
        if (before && procs[i].seconds >= before->seconds) procs[i].cpu = (float)((procs[i].seconds - before->seconds) / dt * 100);
    }
    keep_procs(all, now);
    return dt < GAP;
}

// The name that ps gives: the first argument without its path. A program can choose it, so "node" may call itself "npm".
static void read_proc_name(int pid, char *out, size_t size) {
    static char *buf;
    static int room;
    size_t len = sizeof room;
    if (!buf && !sysctlbyname("kern.argmax", &room, &len, NULL, 0)) buf = malloc((size_t)room + 1);
    int mib[] = {CTL_KERN, KERN_PROCARGS2, pid};
    len = (size_t)room;
    out[0] = 0;
    if (buf && !sysctl(mib, 3, buf, &len, NULL, 0) && len > sizeof(int)) {
        buf[len] = 0;
        const char *p = buf + sizeof(int), *end = buf + len;  // the number of arguments, the path, zeros, the arguments
        p += strlen(p);
        while (p < end && !*p) p++;
        const char *slash = p < end ? strrchr(p, '/') : NULL;
        if (p < end) strlcpy(out, slash && slash[1] ? slash + 1 : p, size);
    }
    if (!out[0]) proc_name(pid, out, (uint32_t)size);
}

// The processes of this user, straight from the kernel. That takes a thirtieth of what ps needs, but is refused for others.
static void read_own_procs(ProcTable *own, const ProcTable *all, bool renamed) {
    static pid_t pids[MAX_PROCS];
    static mach_timebase_info_data_t base;
    static uint64_t looked;
    if (!base.denom) mach_timebase_info(&base);
    double now = now_s(), dt = now - own->at;
    uint64_t ticks = mach_absolute_time();
    int count = proc_listallpids(pids, sizeof pids);
    nprocs = 0;
    for (int i = 0; i < count && i < MAX_PROCS; i++) {
        struct rusage_info_v2 r;
        if (proc_pid_rusage(pids[i], RUSAGE_INFO_V2, (rusage_info_t *)&r)) continue;
        Proc *p = &procs[nprocs++];
        *p = (Proc){.pid = pids[i], .rss_kb = (long)(r.ri_resident_size / 1024), .start = r.ri_proc_start_abstime,
                    .seconds = (double)(r.ri_user_time + r.ri_system_time) * base.numer / base.denom / 1e9};
        memcpy(&p->image, r.ri_uuid, sizeof p->image);
        const Proc *before = find_proc(own, p->pid), *listed = find_proc(all, p->pid);
        if (before && before->start != p->start) before = NULL;
        if (dt < GAP && before) p->cpu = (float)(fmax(p->seconds - before->seconds, 0) / dt * 100);
        else if (dt < GAP && p->start > looked) p->cpu = (float)(p->seconds / dt * 100);  // new since the last time
        else if (listed) p->cpu = listed->cpu;
        if (renamed && listed) strlcpy(p->name, listed->name, sizeof p->name);
        else if (before && before->image == p->image) strlcpy(p->name, before->name, sizeof p->name);
        else read_proc_name(p->pid, p->name, sizeof p->name);
    }
    qsort(procs, (size_t)nprocs, sizeof *procs, by_pid);
    keep_procs(own, now);
    looked = ticks;
}

// A connection of a process to the GPU driver. Large programs have several.
typedef struct { uint64_t id; int pid; double seconds, share; } GpuClient;  // of GPU time so far; percent since the last time, or NONE
enum { MAX_GPU_CLIENTS = 1024 };
static GpuClient gpu_clients[MAX_GPU_CLIENTS];
static int ngpu_clients;

// The driver keeps one entry for each queue of the client, and none if it never gave the GPU any work.
static double gpu_seconds(CFTypeRef usage) {
    if (!usage || CFGetTypeID(usage) != CFArrayGetTypeID() || !CFArrayGetCount(usage)) return NONE;
    double sum = 0;
    int64_t ns;
    for (CFIndex i = 0; i < CFArrayGetCount(usage); i++)
        if (dict_num(CFArrayGetValueAtIndex(usage, i), CFSTR("accumulatedGPUTime"), &ns)) sum += ns / 1e9;
    return sum;
}

// "pid 123, Safari"
static int creator_pid(CFTypeRef creator) {
    char text[128];
    int pid;
    if (!creator || CFGetTypeID(creator) != CFStringGetTypeID() || !CFStringGetCString(creator, text, sizeof text, kCFStringEncodingUTF8)) return -1;
    return sscanf(text, "pid %d", &pid) == 1 ? pid : -1;
}

static const GpuClient *find_gpu_client(uint64_t id) {
    for (int i = 0; i < ngpu_clients; i++) if (gpu_clients[i].id == id) return &gpu_clients[i];
    return NULL;
}

// `dt`: seconds since the last time, or 0 if there was none.
static void keep_gpu_clients(GpuClient *now, int n, double dt) {
    for (int i = 0; i < n; i++) {
        const GpuClient *before = find_gpu_client(now[i].id);
        // One that was not there did all of its work since then. A queue that was closed takes its time with it.
        now[i].share = dt > 0 && dt < GAP ? fmax(now[i].seconds - (before ? before->seconds : 0), 0) / dt * 100 : NONE;
    }
    memcpy(gpu_clients, now, (size_t)n * sizeof *now);
    ngpu_clients = n;
}

static float gpu_of(int pid) {
    double sum = NONE;
    for (int i = 0; i < ngpu_clients; i++)
        if (gpu_clients[i].pid == pid && gpu_clients[i].share >= 0) sum = fmax(sum, 0) + gpu_clients[i].share;
    return (float)sum;
}

static void sample_gpu_clients(void) {
    static GpuClient now[MAX_GPU_CLIENTS];
    static double last;
    int n = 0;
    double dt = since(&last);
    io_iterator_t gpus, clients;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &gpus)) return;
    for (io_service_t gpu; (gpu = IOIteratorNext(gpus)); IOObjectRelease(gpu)) {
        if (IORegistryEntryGetChildIterator(gpu, kIOServicePlane, &clients)) continue;
        for (io_registry_entry_t e; (e = IOIteratorNext(clients)); IOObjectRelease(e)) {
            GpuClient c = {0};
            CFTypeRef usage = IORegistryEntryCreateCFProperty(e, CFSTR("AppUsage"), NULL, 0);
            c.seconds = gpu_seconds(usage);
            if (usage) CFRelease(usage);
            if (c.seconds < 0 || n == MAX_GPU_CLIENTS || IORegistryEntryGetRegistryEntryID(e, &c.id)) continue;
            const GpuClient *before = find_gpu_client(c.id);
            CFTypeRef creator = before ? NULL : IORegistryEntryCreateCFProperty(e, CFSTR("IOUserClientCreator"), NULL, 0);
            c.pid = before ? before->pid : creator_pid(creator);
            if (creator) CFRelease(creator);
            now[n++] = c;
        }
        IOObjectRelease(clients);
    }
    IOObjectRelease(gpus);
    keep_gpu_clients(now, n, dt);
}

static void sample_procs(bool gpu) {
    enum { OTHERS_EVERY = 10 };
    static ProcTable all, own;
    static bool settled;
    bool ask = !settled || now_s() - all.at > OTHERS_EVERY - 1;  // the rounds do not come at exact times
    if (ask) settled = read_ps(&all);
    read_own_procs(&own, &all, ask);
    for (int i = 0; i < all.n && nprocs < MAX_PROCS; i++) {
        struct rusage_info_v2 r;
        if (find_proc(&own, all.list[i].pid)) continue;
        if (proc_pid_rusage(all.list[i].pid, RUSAGE_INFO_V2, (rusage_info_t *)&r) && errno == ESRCH) continue;  // it has ended
        procs[nprocs++] = all.list[i];
    }
    if (gpu) sample_gpu_clients();
    for (int i = 0; i < nprocs; i++) procs[i].gpu = gpu ? gpu_of(procs[i].pid) : NONE;
    vitals_sort(sort_mem);
}

static void sample_thermal(void) {
    static int token = -1;
    uint64_t level = 0;
    if (token == -1 && notify_register_check("com.apple.system.thermalpressurelevel", &token)) token = -2;
    vitals.thermal = token >= 0 && !notify_get_state(token, &level) ? (int)level : -1;
}

void vitals_sample(int what) {
    if (what & S_CPU) sample_cpu();
    if (what & S_MEM) sample_mem();
    if (what & S_NET) sample_net();
    if (what & S_DISK) sample_disk();
    if (what & S_GPU) sample_gpu();
    if (what & S_CLOCKS) sample_report();
    if (what & (S_TEMPS | S_TEMP_CPU | S_TEMP_BATT)) sample_temps(what);
    if (what & S_BATTERY) sample_battery();
    if (what & S_THERMAL) sample_thermal();
    if (what & S_POWER && !smc_float(smc_code("PSTR"), &vitals.sys_w)) vitals.sys_w = NONE;
    if (what & S_PORTS) ports_sample();
    if (what & S_STORAGE) storage_sample(vitals.fs_total, vitals.fs_free);
    if (what & S_PROCS) sample_procs(what & S_PROCS_GPU);
}

// Level 0 is the fastest kind of core and the last level the slowest, but the slowest are numbered first.
static void name_cores(void) {
    int levels = 1, count = 0;
    size_t len = sizeof levels;
    char key[40];
    sysctlbyname("hw.nperflevels", &levels, &len, NULL, 0);
    len = sizeof count;
    sysctlbyname("hw.logicalcpu_max", &count, &len, NULL, 0);
    strcpy(vitals.slow_name, "Efficiency"), strcpy(vitals.fast_name, "Performance");
    len = sizeof vitals.fast_name;
    sysctlbyname("hw.perflevel0.name", vitals.fast_name, &len, NULL, 0);
    if (levels > 1) {
        snprintf(key, sizeof key, "hw.perflevel%d.logicalcpu", levels - 1);
        len = sizeof vitals.ecores;
        sysctlbyname(key, &vitals.ecores, &len, NULL, 0);
        snprintf(key, sizeof key, "hw.perflevel%d.name", levels - 1);
        len = sizeof vitals.slow_name;
        sysctlbyname(key, vitals.slow_name, &len, NULL, 0);
    }
    // The M5 calls them "Super". That name only helps where there are performance cores as well.
    if (levels == 2 && !strcmp(vitals.fast_name, "Super") && strcmp(vitals.slow_name, "Performance")) strcpy(vitals.fast_name, "Performance");
    vitals.slow_core = vitals.slow_name[0], vitals.fast_core = vitals.fast_name[0];

    char kind[MAX_CORES];
    for (int i = 0; i < MAX_CORES; i++) kind[i] = i < vitals.ecores ? vitals.slow_core : vitals.fast_core;
    io_iterator_t it;
    io_registry_entry_t cpus = levels > 2 ? IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus") : 0;
    if (cpus && !IORegistryEntryGetChildIterator(cpus, "IODeviceTree", &it)) {  // three kinds: ask for each core
        for (io_registry_entry_t e; (e = IOIteratorNext(it)); IOObjectRelease(e)) {
            CFDataRef type = IORegistryEntryCreateCFProperty(e, CFSTR("cluster-type"), NULL, 0);
            CFDataRef id = IORegistryEntryCreateCFProperty(e, CFSTR("logical-cpu-id"), NULL, 0);
            uint32_t n = MAX_CORES;
            if (type && id && CFGetTypeID(type) == CFDataGetTypeID() && CFGetTypeID(id) == CFDataGetTypeID() && CFDataGetLength(type) && CFDataGetLength(id) >= 4) {
                memcpy(&n, CFDataGetBytePtr(id), 4);
                char c = (char)CFDataGetBytePtr(type)[0];
                if (n < MAX_CORES) kind[n] = c == 'M' ? 'P' : c == 'P' ? 'S' : c;  // performance, super
            }
            if (type) CFRelease(type);
            if (id) CFRelease(id);
        }
        IOObjectRelease(it);
    }
    if (cpus) IOObjectRelease(cpus);
    int seen[256] = {0};
    for (int i = 0; i < count && i < MAX_CORES; i++)
        snprintf(vitals.core_name[i], sizeof vitals.core_name[i], "%c%d", kind[i], seen[(unsigned char)kind[i]]++ % 100);

    static char fast[8], slow[8];
    snprintf(fast, sizeof fast, "CPU %c", vitals.fast_core), snprintf(slow, sizeof slow, "CPU %c", vitals.slow_core);
    sensors[T_PCPU].name = fast, sensors[T_ECPU].name = slow;
}

static void load_static_info(void) {
    size_t len = sizeof vitals.model;
    sysctlbyname("hw.model", vitals.model, &len, NULL, 0);
    len = sizeof vitals.chip;
    sysctlbyname("machdep.cpu.brand_string", vitals.chip, &len, NULL, 0);
    len = sizeof vitals.os;
    sysctlbyname("kern.osproductversion", vitals.os, &len, NULL, 0);
    uint64_t mem = 0;
    len = sizeof mem;
    sysctlbyname("hw.memsize", &mem, &len, NULL, 0);
    vitals.mem_total = mem;
    name_cores();
    struct timeval tv = {0};
    len = sizeof tv;
    sysctlbyname("kern.boottime", &tv, &len, NULL, 0);
    vitals.boot = tv.tv_sec;
}

int vitals_list_sensors(void) {
    SmcMessage in = {.key = smc_code("#KEY"), .command = SMC_KEY_INFO}, out;
    if (!smc_call(&in, &out)) return fputs("macvitals: cannot read AppleSMC\n", stderr), 1;
    in.info.size = out.info.size;
    in.command = SMC_READ;
    if (!smc_call(&in, &out)) return fputs("macvitals: cannot read AppleSMC\n", stderr), 1;
    uint32_t n = (uint32_t)out.bytes[0] << 24 | (uint32_t)out.bytes[1] << 16 | (uint32_t)out.bytes[2] << 8 | out.bytes[3];
    for (uint32_t i = 0; i < n; i++) {
        SmcMessage q = {.command = SMC_KEY_AT_INDEX, .data32 = i};
        double v;
        if (!smc_call(&q, &out) || out.key >> 24 != 'T') continue;
        uint32_t k = out.key;
        if (smc_float(k, &v) && v > 0 && v < 130) printf("%c%c%c%c  %6.1f °C\n", k >> 24, k >> 16 & 255, k >> 8 & 255, k & 255, v);
    }
    return 0;
}

bool vitals_open(void) {
    int arm = 0;
    size_t len = sizeof arm;
    if (sysctlbyname("hw.optional.arm64", &arm, &len, NULL, 0) || !arm) return false;
    load_static_info();
    choose_sensor_keys();
    smc_open();
    report_open();
    vitals_sample(S_ALL & ~(S_PROCS | S_PORTS));  // rates need an earlier reading; these two take long, and not everyone asks for them
    return true;
}
