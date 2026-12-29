// Tests of how processes are counted towards an app. This test plays the app, and starts some processes of its own.
#include "../Sources/Core/apps.c"
#include <math.h>
#include <signal.h>
#include <spawn.h>
#include <sys/mman.h>
#include <sys/sysctl.h>
#include <unistd.h>
#include <util.h>

static int checks, failures;
static void check(const char *name, bool ok) {
    checks++;
    if (!ok) failures++;
    printf("%s %s\n", ok ? "ok  " : "FAIL", name);
}
static void burn(double seconds) {
    clock_t end = clock() + (clock_t)(seconds * CLOCKS_PER_SEC);
    while (clock() < end) {}
}
// How much of its work a process does on the performance cores, over the next moment.
static double fast_share(pid_t pid) {
    struct rusage_info_v6 a = {0}, b = {0};
    usleep(150000);
    proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&a);
    usleep(400000);
    proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&b);
    return b.ri_cycles > a.ri_cycles ? (double)(b.ri_pcycles - a.ri_pcycles) / (double)(b.ri_cycles - a.ri_cycles) : 0;
}
static AppUse look(int pid) {
    AppUse app = {.pid = pid};
    apps_sample(&app, 1);
    return app;
}

int main(void) {
    char a[256];
    find_bundle("/Applications/A.app/Contents/Frameworks/A Helper.app/Contents/MacOS/A Helper", a, sizeof a);
    check("the outermost app is what a program belongs to", !strcmp(a, "/Applications/A.app/"));
    check("programs of the user are tools", is_tool("/opt/homebrew/bin/node", a) && is_tool("/bin/zsh", a));
    check("even if they are wrapped in an app of their own", is_tool("/opt/homebrew/Frameworks/Python.framework/Versions/3.12/Resources/Python.app/Contents/MacOS/Python", a));
    check("helpers in the app are not", !is_tool("/Applications/A.app/Contents/Frameworks/A Helper.app/Contents/MacOS/A Helper", a));
    check("services of macOS are not", !is_tool("/System/Library/Frameworks/Metal.framework/XPCServices/MTLCompilerService.xpc/Contents/MacOS/MTLCompilerService", a) && !is_tool("/usr/libexec/sharingd", a));
    check("a program without a known path is not", !is_tool("", a));

    AppUse names = {0};
    add_tool(&names, "/usr/bin/git");
    add_tool(&names, "/opt/homebrew/bin/node");
    add_tool(&names, "/usr/bin/git");
    add_tool(&names, "/Users/a/versions/2.1.358");
    check("each tool is named once, and a version is no name", names.tools == 4 && !strcmp(names.tool_names, "git, node"));
    add_tool(&names, "/usr/bin/it");
    check("a name inside another one still counts", !strcmp(names.tool_names, "git, node, it"));
    for (int i = 0; i < 20; i++) { char path[32]; snprintf(path, sizeof path, "/bin/tool-%c", 'a' + i); add_tool(&names, path); }
    check("a long list ends with a whole name", strlen(names.tool_names) < sizeof names.tool_names && names.tool_names[strlen(names.tool_names) - 2] == '-');

    int me = getpid();
    AppUse first = look(me);
    check("the app counts itself", first.processes >= 1 && first.memory > 1e5 && labs(first.opened - time(NULL)) < 60);
    check("nothing is known about its load the first time", first.seconds == 0);
    check("it has no tools and no terminal of its own", first.tools == 0 && !first.terminal);

    const size_t size = 64 << 20;
    int ready[2];
    pipe(ready);
    pid_t child = fork();
    if (!child) {
        char *room = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
        arc4random_buf(room, size);
        burn(0.2);
        write(ready[1], "", 1);
        pause();
        _exit(0);
    }
    char byte;
    read(ready[0], &byte, 1);
    AppUse second = look(me);
    check("a child counts towards the app", second.processes == first.processes + 1 && second.memory - first.memory > size * 0.95 && second.memory - first.memory < size * 1.3);
    check("so does the work it did since the last time", second.seconds > 0.18 && second.seconds < 1.5);
    AppUse third = look(me);
    check("work is counted once", third.seconds < 0.1);
    AppUse two[] = {{.pid = me}, {.pid = child}};
    apps_sample(two, 2);
    check("an app started by another app counts for itself", two[0].processes == first.processes && two[1].processes == 1 && two[1].memory > size * 0.95);
    kill(child, SIGKILL);
    waitpid(child, NULL, 0);
    AppUse gone[] = {{.pid = me}, {.pid = child}};
    apps_sample(gone, 2);
    check("an app that ended has no processes", gone[1].processes == 0 && gone[1].memory == 0 && gone[0].processes == first.processes);

    pid_t sleeper;
    char *args[] = {"sleep", "20", NULL}, *none[] = {NULL};
    posix_spawn(&sleeper, "/bin/sleep", NULL, NULL, args, none);
    usleep(100000);
    AppUse tool = look(me);
    check("a program from elsewhere is a tool, but no terminal", tool.tools == 1 && !strcmp(tool.tool_names, "sleep") && tool.terminal == first.terminal);
    kill(sleeper, SIGKILL);
    waitpid(sleeper, NULL, 0);

    int master;
    pid_t shell = forkpty(&master, NULL, NULL, NULL);
    if (!shell) { execle("/bin/sh", "sh", "-c", "sleep 20; true", NULL, none); _exit(1); }
    usleep(200000);
    AppUse term = look(me);
    check("a shell in a terminal is noticed", term.terminal && strstr(term.tool_names, "sh"));
    kill(-shell, SIGKILL);
    kill(shell, SIGKILL);
    close(master);
    waitpid(shell, NULL, 0);

    // A child that never rests, and one that it starts while it is slowed.
    pid_t worker = fork();
    if (!worker) {
        usleep(600000);
        if (!fork()) burn(20);
        burn(20);
        _exit(0);
    }
    usleep(200000);
    look(me);
    apps_slow(me);
    look(me);
    usleep(700000);
    look(me);       // from here on it is busy all the time
    usleep(500000);
    AppUse busy = look(me);
    check("a busy process could use a whole core", busy.demand > 0.7 && busy.demand < 1.5);
    pid_t late = 0;
    proc_listchildpids(worker, &late, sizeof late);
    check("a slowed process starts others as before", late > 0);
    // A virtual machine, as on GitHub, does not tell the kinds of cores apart.
    int virtual = 0;
    size_t length = sizeof virtual;
    sysctlbyname("kern.hv_vmm_present", &virtual, &length, NULL, 0);
    if (virtual) puts("skip which cores a slowed process gets: this is a virtual machine");
    if (!virtual) check("it gets no performance cores", fast_share(worker) < 0.05);
    if (!virtual) check("nor does what it starts", fast_share(late) < 0.05);
    apps_free(me);
    if (!virtual) check("both get them back", fast_share(worker) > 0.3 && fast_share(late) > 0.3);
    apps_slow(me);
    AppUse other = {.pid = 1};
    apps_sample(&other, 1);
    if (!virtual) check("so does what outlives its app", fast_share(worker) > 0.3 && fast_share(late) > 0.3);
    kill(late, SIGKILL);
    kill(worker, SIGKILL);
    waitpid(worker, NULL, 0);

    IOPMAssertionID awake;
    if (!IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleSystemSleep, kIOPMAssertionLevelOn, CFSTR("MacVitals test"), &awake)) {
        AppUse up = look(me);
        check("an app that keeps the Mac awake is noticed, with its reason", up.awake == AWAKE_OTHER && !strcmp(up.awake_for, "MacVitals test"));
        IOPMAssertionRelease(awake);
    }
    if (!IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep, kIOPMAssertionLevelOn, CFSTR("Đang phát một video có tên rất dài, dài hơn chỗ dành cho nó"), &awake)) {
        check("so is one that keeps the screen on", look(me).awake == AWAKE_SCREEN);
        IOPMAssertionRelease(awake);
    }
    check("afterwards it is not", !look(me).awake);
    // What the sound system notes for an app that plays or listens.
    const void *keys[] = {CFSTR("ResourcesUsed"), kIOPMAssertionTypeKey}, *used[] = {CFSTR("audio-in"), CFSTR("BuiltInMicrophoneDevice")};
    CFArrayRef list = CFArrayCreate(NULL, used, 2, &kCFTypeArrayCallBacks);
    const void *values[] = {list, kIOPMAssertPreventUserIdleSystemSleep};
    CFDictionaryRef listening = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    check("a microphone is told from a speaker", reason(listening) == AWAKE_MICROPHONE);

    printf("%d checks, %d failed\n", checks, failures);
    return failures > 0;
}
