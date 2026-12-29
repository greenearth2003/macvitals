#include "apps.h"
#include "vitals.h"
#include <IOKit/pwr_mgt/IOPMLib.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/param.h>
#include <sys/resource.h>

// What macOS itself uses to tell which app a process works for, as in its questions about permissions.
extern pid_t responsibility_get_pid_responsible_for_pid(pid_t pid) __attribute__((weak_import));

typedef struct {
    int pid, parent, app;  // app: index into the list of the caller, or -1
    int owner, slow_for;   // the process of that app, and of the app that this one was slowed with; 0 for none
    uint64_t start;        // tells a process from a later one with the same id
    double seconds, memory, runnable;
    bool terminal;
} Task;

// The last two samples: [current] is the newer one.
static Task lists[2][MAX_PROCS];
static int current, counts[2];

static int by_pid(const void *a, const void *b) { return ((const Task *)a)->pid - ((const Task *)b)->pid; }

static Task *find(Task *tasks, int n, int pid) {
    Task key = {.pid = pid};
    return bsearch(&key, tasks, (size_t)n, sizeof *tasks, by_pid);
}

static int index_of(const AppUse *apps, int count, int pid) {
    for (int i = 0; i < count; i++) if (apps[i].pid == pid) return i;
    return -1;
}

// The app itself, the nearest app that started the process, or the one that macOS holds responsible.
// Helpers that macOS starts for an app have no other link to it than the last.
static int app_of(const AppUse *apps, int count, Task *tasks, int n, int pid) {
    int at = pid;
    for (int depth = 0; depth < 32 && at > 1; depth++) {
        int app = index_of(apps, count, at);
        if (app >= 0) return app;
        const Task *t = find(tasks, n, at);
        if (!t) break;
        at = t->parent;
    }
    return &responsibility_get_pid_responsible_for_pid ? index_of(apps, count, responsibility_get_pid_responsible_for_pid(pid)) : -1;
}

// The folder of the app that a program belongs to: "/Applications/A.app/" of ".../A.app/Contents/Helpers/B.app/Contents/MacOS/B".
static void find_bundle(const char *path, char *out, size_t size) {
    const char *end = strstr(path, ".app/");
    strlcpy(out, path, size);
    if (end && (size_t)(end - path) + 5 < size) out[end - path + 5] = 0;
}

// Whether a program is neither part of the app in `bundle` nor of macOS.
static bool is_tool(const char *path, const char *bundle) {
    static const char *const system[] = {"/System/", "/usr/libexec/", "/Library/Apple/"};
    if (path[0] != '/' || (bundle[0] && !strncmp(path, bundle, strlen(bundle)))) return false;
    for (size_t i = 0; i < sizeof system / sizeof *system; i++) if (!strncmp(path, system[i], strlen(system[i]))) return false;
    return true;
}

static void add_tool(AppUse *app, const char *path) {
    char name[sizeof app->tool_names], *list = app->tool_names;
    const char *slash = strrchr(path, '/');
    strlcpy(name, slash ? slash + 1 : path, sizeof name);
    app->tools++;
    // Some programs are named after their version, which says nothing.
    if (!name[0] || (name[0] >= '0' && name[0] <= '9')) return;
    for (const char *at = list; (at = strstr(at, name)); at++) {
        char end = at[strlen(name)];
        if ((at == list || at[-1] == ' ') && (!end || end == ',')) return;
    }
    size_t used = strlen(list);
    if (used + strlen(name) + 2 < sizeof app->tool_names) snprintf(list + used, sizeof app->tool_names - used, "%s%s", used ? ", " : "", name);
}

static int number(CFDictionaryRef d, CFStringRef key) {
    int64_t value;
    return dict_num(d, key, &value) ? (int)value : -1;
}

static bool keeps_awake(CFDictionaryRef assertion) {
    CFStringRef type = CFDictionaryGetValue(assertion, kIOPMAssertionTypeKey);
    if (!type || CFGetTypeID(type) != CFStringGetTypeID() || number(assertion, kIOPMAssertionLevelKey) != kIOPMAssertionLevelOn) return false;
    return CFEqual(type, kIOPMAssertPreventUserIdleSystemSleep) || CFEqual(type, kIOPMAssertPreventUserIdleDisplaySleep) || CFEqual(type, kIOPMAssertionTypePreventSystemSleep)
        || CFEqual(type, kIOPMAssertionTypeNoIdleSleep) || CFEqual(type, kIOPMAssertionTypeNoDisplaySleep);
}

static bool mentions(CFDictionaryRef assertion, CFStringRef resource) {
    CFArrayRef used = CFDictionaryGetValue(assertion, CFSTR("ResourcesUsed"));
    if (!used || CFGetTypeID(used) != CFArrayGetTypeID()) return false;
    for (CFIndex i = 0; i < CFArrayGetCount(used); i++) {
        CFStringRef text = CFArrayGetValueAtIndex(used, i);
        if (CFGetTypeID(text) == CFStringGetTypeID() && CFStringHasPrefix(text, resource)) return true;
    }
    return false;
}

static int reason(CFDictionaryRef assertion) {
    int sound = (mentions(assertion, CFSTR("audio-out")) ? AWAKE_SOUND : 0) | (mentions(assertion, CFSTR("audio-in")) ? AWAKE_MICROPHONE : 0);
    if (sound) return sound;
    CFStringRef type = CFDictionaryGetValue(assertion, kIOPMAssertionTypeKey);
    return CFEqual(type, kIOPMAssertPreventUserIdleDisplaySleep) || CFEqual(type, kIOPMAssertionTypeNoDisplaySleep) ? AWAKE_SCREEN : AWAKE_OTHER;
}

typedef struct { AppUse *apps; int count, n; Task *tasks; } Search;

static void mark_awake(const Search *s, int pid, CFDictionaryRef assertion) {
    const Task *t = pid > 0 ? find(s->tasks, s->n, pid) : NULL;
    if (!t || t->app < 0) return;
    AppUse *app = &s->apps[t->app];
    int why = reason(assertion);
    app->awake |= why;
    CFStringRef name = CFDictionaryGetValue(assertion, kIOPMAssertionNameKey);
    if (why != AWAKE_OTHER || app->awake_for[0] || !name || CFGetTypeID(name) != CFStringGetTypeID()) return;
    // Cut at a whole character if it is long.
    CFIndex used = 0;
    CFStringGetBytes(name, CFRangeMake(0, CFStringGetLength(name)), kCFStringEncodingUTF8, 0, false, (UInt8 *)app->awake_for, sizeof app->awake_for - 1, &used);
    app->awake_for[used] = 0;
}

static void read_assertions(const void *key, const void *value, void *context) {
    int pid = -1;
    CFNumberGetValue(key, kCFNumberIntType, &pid);
    for (CFIndex i = 0; i < CFArrayGetCount(value); i++) {
        CFDictionaryRef assertion = CFArrayGetValueAtIndex(value, i);
        if (!keeps_awake(assertion)) continue;
        mark_awake(context, pid, assertion);
        mark_awake(context, number(assertion, CFSTR("AssertionOnBehalfOfPID")), assertion);  // the sound system does it for whoever plays
    }
}

static void set_slow(Task *t, int app) {
    setpriority(PRIO_DARWIN_PROCESS, (id_t)t->pid, app ? PRIO_DARWIN_BG : 0);
    t->slow_for = app;
}

void apps_slow(int app) {
    Task *tasks = lists[current];
    for (int i = 0; i < counts[current]; i++) if (tasks[i].owner == app && tasks[i].slow_for != app) set_slow(&tasks[i], app);
}

void apps_free(int app) {
    Task *tasks = lists[current];
    // All of them, not only those slowed here: what a slowed process starts is slowed from birth.
    for (int i = 0; i < counts[current]; i++) if (tasks[i].owner == app) set_slow(&tasks[i], 0);
}

void apps_sample(AppUse *apps, int count) {
    static pid_t pids[MAX_PROCS];
    static uint64_t looked;
    static mach_timebase_info_data_t base;
    if (!base.denom) mach_timebase_info(&base);
    Task *tasks = lists[!current], *before = lists[current];
    int n = 0, before_n = counts[current], listed = proc_listallpids(pids, sizeof pids);
    uint64_t ticks = mach_absolute_time();
    double passed = (double)(ticks - looked) * base.numer / base.denom / 1e9;
    for (int i = 0; i < count; i++) apps[i] = (AppUse){.pid = apps[i].pid};
    for (int i = 0; i < listed && i < MAX_PROCS; i++) {
        struct rusage_info_v4 r;
        struct proc_bsdinfo info;
        // Refused for the processes of others, which belong to no app of this user.
        if (proc_pid_rusage(pids[i], RUSAGE_INFO_V4, (rusage_info_t *)&r) || proc_pidinfo(pids[i], PROC_PIDTBSDINFO, 0, &info, sizeof info) != sizeof info) continue;
        tasks[n++] = (Task){.pid = pids[i], .parent = (int)info.pbi_ppid, .app = -1, .start = r.ri_proc_start_abstime, .memory = (double)r.ri_phys_footprint,
                            .seconds = (double)(r.ri_user_time + r.ri_system_time) * base.numer / base.denom / 1e9,
                            .runnable = (double)r.ri_runnable_time * base.numer / base.denom / 1e9, .terminal = info.e_tdev != (uint32_t)NODEV};
        int own = index_of(apps, count, pids[i]);
        if (own >= 0) apps[own].opened = (long)info.pbi_start_tvsec;
    }
    qsort(tasks, (size_t)n, sizeof *tasks, by_pid);
    for (int i = 0; i < n; i++) {
        Task *t = &tasks[i];
        const Task *old = find(before, before_n, t->pid);
        if (old && old->start != t->start) old = NULL;
        t->app = app_of(apps, count, tasks, n, t->pid);
        t->owner = t->app >= 0 ? apps[t->app].pid : 0;
        t->slow_for = old ? old->slow_for : 0;
        if (t->slow_for && t->slow_for != t->owner) set_slow(t, 0);     // it outlived its app
        if (t->app < 0) continue;
        AppUse *app = &apps[t->app];
        app->processes++;
        app->memory += t->memory;
        if (old && passed > 0) app->demand = fmax(app->demand, (t->runnable - old->runnable) / passed);
        if (old) app->seconds += t->seconds > old->seconds ? t->seconds - old->seconds : 0;
        else if (looked && t->start > looked) app->seconds += t->seconds;
        if (t->pid == app->pid) continue;
        char path[PROC_PIDPATHINFO_MAXSIZE] = "", own[PROC_PIDPATHINFO_MAXSIZE] = "", bundle[PROC_PIDPATHINFO_MAXSIZE];
        proc_pidpath(t->pid, path, sizeof path);
        proc_pidpath(app->pid, own, sizeof own);
        find_bundle(own, bundle, sizeof bundle);
        app->terminal |= t->terminal;
        if (is_tool(path, bundle)) add_tool(app, path);
    }
    CFDictionaryRef assertions = NULL;
    if (!IOPMCopyAssertionsByProcess(&assertions) && assertions) {
        CFDictionaryApplyFunction(assertions, read_assertions, &(Search){apps, count, n, tasks});
        CFRelease(assertions);
    }
    current = !current;
    counts[current] = n;
    looked = ticks;
}
