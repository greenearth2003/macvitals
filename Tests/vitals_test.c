// Tests how the numbers of the system are picked out. Uses the processes of this Mac, but no sensors.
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
    check(channel_kind("ECPU0", false) == CHANNEL_ECPU && channel_kind("PACC0_PCPU0", false) == CHANNEL_PCPU, "cores of a chip");
    check(channel_kind("DIE_1_PCPU1_CPU0", false) == CHANNEL_PCPU && !channel_kind("MCPU0", false), "cores of an Ultra, and none of the middle kind");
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
    sample_procs();
    check(nprocs > 20 && listed(1), "processes of the system are there");
    check(once_each(), "each process once");
    Proc *me = listed(getpid());
    check(me && !strcmp(me->name, getprogname()) && me->rss_kb > 500, "so is this one, with its name and memory");

    // The shell becomes another program under the same id.
    pid_t child;
    char *args[] = {"/bin/sh", "-c", "sleep 0.7; exec /bin/sleep 20", NULL};
    check(!posix_spawn(&child, args[0], NULL, NULL, args, environ), "a program starts");
    usleep(300000);
    sample_procs();
    check(listed(child) && !strcmp(listed(child)->name, "sh"), "a new process shows up in the next round");
    for (double end = now_s() + 0.6; now_s() < end;) {}
    sample_procs();
    me = listed(getpid());
    check(me && me->cpu > 25 && me->cpu < 130, "a process that keeps a core busy says so");
    sample_procs();
    check(listed(child) && !strcmp(listed(child)->name, "sleep"), "a process that turns into another program gets its name");
    kill(child, SIGKILL);
    waitpid(child, NULL, 0);
    sample_procs();
    check(!listed(child), "one that has ended is gone");
    check(nprocs > 20 && listed(1) && once_each(), "those of the system stay between two rounds of ps");
}

int main(void) {
    channels_are_told_apart();
    interfaces_are_chosen();
    processes_are_followed();
    printf("%d failed\n", failures);
    return failures != 0;
}
