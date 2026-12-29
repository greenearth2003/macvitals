// Tests how the numbers of the system are picked out. Uses the processes of this Mac, but no sensors.
#define smc_float made_up_sensor
#include "../Sources/Core/vitals.c"  // for its static functions

#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>

extern char **environ;
static int failures;

static void check(bool ok, const char *what) {
    printf("%s  %s\n", ok ? "ok  " : "FAIL", what);
    failures += !ok;
}

static void channels_are_told_apart(void) {
    check(channel_kind("GPU Energy", true) == CHANNEL_GPU, "the power of the GPU");
    check(!channel_kind("GPU SRAM Energy", true) && !channel_kind("PCPU Energy", true), "no other energy channel");
    check(channel_kind("GPUPH", false) == CHANNEL_GPU_CLOCK && !channel_kind("BSTGPUPH", false) && !channel_kind("GPU_CLTM", false), "the clock speeds of the GPU");
    check(channel_kind("ECPU0", false) == CHANNEL_ECPU && channel_kind("PACC0_PCPU0", false) == CHANNEL_PCPU, "cores of a chip");
    check(channel_kind("DIE_1_PCPU1_CPU0", false) == CHANNEL_PCPU && !channel_kind("MCPU0", false), "cores of an Ultra, and none of the middle kind");
}

static void gpu_clocks_are_counted(void) {
    check(gpu_state("OFF") == 0 && gpu_state("IDLE") == 0 && gpu_state("P1") == 1 && gpu_state("P12") == 12, "states of the GPU by their names");
    memcpy(freq_gpu, (uint32_t[32]){0, 400000, 800000, 1600000}, sizeof freq_gpu);
    list_gpu_clocks();
    check(vitals.gpu_clocks == 3 && fabs(vitals.gpu_clock[2] - 1.6) < 1e-9, "the zero in the table is not a clock speed");
    vitals.gpu = 0.9;
    sum_up_gpu((double[64]){0});
    check(vitals.gpu == 0.9, "without a report, the load of the registry stays");
    sum_up_gpu((double[64]){50, 25, 0, 25});
    check(vitals.gpu == 0.5, "the load is measured over the same time as the clock speeds");
    check(vitals.gpu_off == 0.5 && vitals.gpu_share[0] == 0.25 && vitals.gpu_share[2] == 0.25 && fabs(vitals.gpu_ghz - 1.0) < 1e-9, "time at each clock speed, and the average while working");
    sum_up_gpu((double[64]){100});
    check(vitals.gpu_ghz == NONE && vitals.gpu_off == 1 && !vitals.gpu_share[2], "a GPU that is off has no clock speed");
}

static bool counts(const char *name) {
    struct { struct if_msghdr2 m; struct sockaddr_dl dl; } message = {.m = {.ifm_type = RTM_IFINFO2, .ifm_addrs = RTA_IFP}, .dl = {.sdl_family = AF_LINK, .sdl_nlen = (u_char)strlen(name)}};
    memcpy(message.dl.sdl_data, name, strlen(name));
    return is_ethernet_or_wifi(&message.m);
}

static void interfaces_are_chosen(void) {
    check(counts("en0") && counts("en12"), "Wi-Fi and Ethernet count");
    check(!counts("utun3") && !counts("bridge0") && !counts("lo0") && !counts("e"), "tunnels, bridges and the Mac itself do not");
}

static struct { const char *key; double temp; } made_up[8];

bool made_up_sensor(uint32_t key, double *value) {
    for (int i = 0; i < 8 && made_up[i].key; i++)
        if (smc_code(made_up[i].key) == key) return *value = made_up[i].temp, true;
    return false;
}

static void measure_chip(const char *chip) {
    strlcpy(vitals.chip, chip, sizeof vitals.chip);
    for (int i = 0; i < T_COUNT; i++) sensors[i].now = sensors[i].max = NONE, sensors[i].seen = 0;
    sensors[T_PCPU].keys = sensors[T_ECPU].keys = sensors[T_GPU].keys = NULL;
    choose_sensor_keys();
    sample_temps(S_TEMPS);
}

static bool reads(int sensor, double temp) { return fabs(sensors[sensor].now - temp) < 0.01; }

static void temperatures_fit_the_chip(void) {
    // An M5 under load.
    memcpy(made_up, (typeof(made_up)){{"Tp00", 80}, {"Tp0O", 84}, {"Te04", 70}, {"Te08", 68}, {"Tg0U", 72}, {"TPD0", 66}, {"TVD0", 88}, {"TH0x", 95}}, sizeof made_up);
    measure_chip("Apple M5");
    check(reads(T_PCPU, 82) && reads(T_ECPU, 69), "M5: super and efficiency cores by their own sensors");
    check(reads(T_HOT, 88) && sensors[T_HOT].max == sensors[T_HOT].now, "M5: the hottest point, and the highest so far");
    made_up[6].temp = 60, sample_temps(S_TEMPS);
    check(reads(T_HOT, 84) && sensors[T_HOT].max == 88, "never below a single sensor of the chip, nor that of the SSD; the highest stays");
    measure_chip("Apple M5 Max");
    check(reads(T_PCPU, 80) && reads(T_ECPU, 84), "M5 Max: super and performance cores");

    memcpy(made_up, (typeof(made_up)){{"Tp01", 90}, {"Te05", 85}, {"TPD0", 70}, {"TVD0", 78}, {"TCMz", 102}}, sizeof made_up);
    measure_chip("Apple M4");
    check(reads(T_HOT, 102), "M4: the hottest point has a sensor of its own");
    made_up[4].temp = 0, made_up[3].temp = 0;
    measure_chip("Apple M4");
    check(reads(T_HOT, 90), "without such a sensor, the hottest one that was read");
    measure_chip("Apple M99");
    check(reads(T_HOT, 70) && sensors[T_PCPU].now < 0, "an unknown chip still has a hottest point");
}

static Proc *listed(int pid) {
    for (int i = 0; i < nprocs; i++) if (procs[i].pid == pid) return &procs[i];
    return NULL;
}

static bool once_each(void) {
    qsort(procs, (size_t)nprocs, sizeof *procs, by_pid);
    for (int i = 1; i < nprocs; i++) if (procs[i].pid == procs[i - 1].pid) return false;
    return true;
}

static void processes_are_followed(void) {
    sample_procs(false);
    check(nprocs > 20 && listed(1), "processes of the system are there");
    check(once_each(), "each process once");
    Proc *me = listed(getpid());
    check(me && !strcmp(me->name, getprogname()) && me->rss_kb > 500, "so is this one, with its name and memory");

    // The shell becomes another program under the same id.
    pid_t child;
    char *args[] = {"/bin/sh", "-c", "sleep 0.7; exec /bin/sleep 20", NULL};
    check(!posix_spawn(&child, args[0], NULL, NULL, args, environ), "a program starts");
    usleep(300000);
    sample_procs(false);
    check(listed(child) && !strcmp(listed(child)->name, "sh"), "a new process shows up in the next round");
    for (double end = now_s() + 0.6; now_s() < end;) {}
    sample_procs(false);
    me = listed(getpid());
    check(me && me->cpu > 25 && me->cpu < 130, "a process that keeps a core busy says so");
    sample_procs(false);
    check(listed(child) && !strcmp(listed(child)->name, "sleep"), "a process that turns into another program gets its name");
    kill(child, SIGKILL);
    waitpid(child, NULL, 0);
    sample_procs(false);
    check(!listed(child), "one that has ended is gone");
    check(nprocs > 20 && listed(1) && once_each(), "those of the system stay between two rounds of ps");
}

static CFArrayRef queues(int n, const int64_t *ns) {
    CFMutableArrayRef list = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    for (int i = 0; i < n; i++) {
        CFNumberRef time = CFNumberCreate(NULL, kCFNumberSInt64Type, &ns[i]);
        CFTypeRef key = CFSTR("accumulatedGPUTime"), value = time;
        CFDictionaryRef queue = CFDictionaryCreate(NULL, &key, &value, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFArrayAppendValue(list, queue);
        CFRelease(queue), CFRelease(time);
    }
    return list;
}

static bool is(float percent, double expected) { return fabs(percent - expected) < 0.01; }

static void gpu_time_goes_to_its_process(void) {
    check(gpu_seconds(queues(2, (int64_t[]){1500000000, 500000000})) == 2, "the time of all queues, in seconds");
    check(gpu_seconds(queues(0, NULL)) < 0 && gpu_seconds(NULL) < 0 && gpu_seconds(CFSTR("?")) < 0, "none, if it never used the GPU");
    check(creator_pid(CFSTR("pid 123, Google Chrome He")) == 123 && creator_pid(CFSTR("pid 7, pid 8, x")) == 7, "the process that a client belongs to");
    check(creator_pid(CFSTR("Safari")) < 0 && creator_pid(NULL) < 0, "or none");

    keep_gpu_clients((GpuClient[]){{.id = 1, .pid = 10, .seconds = 5}, {.id = 2, .pid = 20, .seconds = 9}}, 2, 0);
    check(gpu_of(10) < 0, "one reading is not enough");
    keep_gpu_clients((GpuClient[]){{.id = 2, .pid = 20, .seconds = 9}, {.id = 1, .pid = 10, .seconds = 5.5}, {.id = 3, .pid = 10, .seconds = 0.2}}, 3, 2);
    check(is(gpu_of(10), 35), "what all clients of a process did since then, also a new one");
    check(is(gpu_of(20), 0) && gpu_of(30) < 0, "an idle process is told from one without the GPU");
    keep_gpu_clients((GpuClient[]){{.id = 1, .pid = 10, .seconds = 3}}, 1, 2);
    check(is(gpu_of(10), 0) && gpu_of(20) < 0, "a closed queue does not count backwards, and a closed client is gone");
    keep_gpu_clients((GpuClient[]){{.id = 1, .pid = 10, .seconds = 99}}, 1, GAP + 1);
    check(gpu_of(10) < 0, "after a long pause, the first reading again says nothing");
    ngpu_clients = 0;

    sample_procs(true);
    usleep(300000);
    sample_procs(true);
    double sum = 0;
    for (int i = 0; i < nprocs; i++) sum += fmax(procs[i].gpu, 0);
    check(sum >= 0 && sum < 300, "readings of this Mac are possible ones");
    sample_procs(false);
    check(listed(1)->gpu < 0, "nothing if nobody asked");
}

int main(void) {
    channels_are_told_apart();
    gpu_clocks_are_counted();
    interfaces_are_chosen();
    temperatures_fit_the_chip();
    processes_are_followed();
    gpu_time_goes_to_its_process();
    printf("%d failed\n", failures);
    return failures != 0;
}
