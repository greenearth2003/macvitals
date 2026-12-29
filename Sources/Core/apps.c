#include "apps.h"
#include "vitals.h"
#include <IOKit/pwr_mgt/IOPMLib.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/param.h>
#include <sys/resource.h>

// What macOS itself uses to tell which app a process works for, as in its questions about permissions.
extern pid_t responsibility_get_pid_responsible_for_pid(pid_t pid) __attribute__((weak_import));

typedef struct {
    int pid, parent, app;  // app: index into the list of the caller, or -1
    uint64_t start;        // tells a process from a later one with the same id
    double seconds, memory;
    bool terminal;
} Task;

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

typedef struct { AppUse *apps; int count, n; Task *tasks; } Search;

static void mark_busy(const Search *s, int pid) {
    const Task *t = pid > 0 ? find(s->tasks, s->n, pid) : NULL;
    if (t && t->app >= 0) s->apps[t->app].busy = true;
}

static void read_assertions(const void *key, const void *value, void *context) {
    int pid = -1;
    CFNumberGetValue(key, kCFNumberIntType, &pid);
    for (CFIndex i = 0; i < CFArrayGetCount(value); i++) {
        CFDictionaryRef assertion = CFArrayGetValueAtIndex(value, i);
        if (!keeps_awake(assertion)) continue;
        mark_busy(context, pid);
        mark_busy(context, number(assertion, CFSTR("AssertionOnBehalfOfPID")));  // the sound system does it for whoever plays
    }
}

void apps_sample(AppUse *apps, int count) {
    static pid_t pids[MAX_PROCS];
    static Task lists[2][MAX_PROCS];
    static int current, before_n;
    static uint64_t looked;
    static mach_timebase_info_data_t base;
    if (!base.denom) mach_timebase_info(&base);
    Task *tasks = lists[!current], *before = lists[current];
    int n = 0, listed = proc_listallpids(pids, sizeof pids);
    uint64_t ticks = mach_absolute_time();
    for (int i = 0; i < count; i++) apps[i] = (AppUse){.pid = apps[i].pid};
    for (int i = 0; i < listed && i < MAX_PROCS; i++) {
        struct rusage_info_v2 r;
        struct proc_bsdinfo info;
        // Refused for the processes of others, which belong to no app of this user.
        if (proc_pid_rusage(pids[i], RUSAGE_INFO_V2, (rusage_info_t *)&r) || proc_pidinfo(pids[i], PROC_PIDTBSDINFO, 0, &info, sizeof info) != sizeof info) continue;
        tasks[n++] = (Task){.pid = pids[i], .parent = (int)info.pbi_ppid, .app = -1, .start = r.ri_proc_start_abstime, .memory = (double)r.ri_phys_footprint,
                            .seconds = (double)(r.ri_user_time + r.ri_system_time) * base.numer / base.denom / 1e9, .terminal = info.e_tdev != (uint32_t)NODEV};
        int own = index_of(apps, count, pids[i]);
        if (own >= 0) apps[own].opened = (long)info.pbi_start_tvsec;
    }
    qsort(tasks, (size_t)n, sizeof *tasks, by_pid);
    for (int i = 0; i < n; i++) {
        Task *t = &tasks[i];
        if ((t->app = app_of(apps, count, tasks, n, t->pid)) < 0) continue;
        AppUse *app = &apps[t->app];
        const Task *old = find(before, before_n, t->pid);
        app->processes++;
        app->memory += t->memory;
        if (old && old->start == t->start) app->seconds += t->seconds > old->seconds ? t->seconds - old->seconds : 0;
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
    before_n = n;
    looked = ticks;
}
