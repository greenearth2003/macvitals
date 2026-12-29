// How much each open app takes, together with everything that it runs.
// Not thread-safe: call it from the thread that calls vitals.h.
#ifndef APPS_H
#define APPS_H

#include <stdbool.h>

typedef struct {
    int pid;             // set by the caller: the process of the app itself
    int processes;       // 0 if the app is gone
    double memory;       // bytes, counted as in Activity Monitor
    double seconds;      // of processor time since the last call
    long opened;         // Unix time
    bool terminal;       // a terminal is open in it, so something may be running there
    bool busy;           // it keeps the Mac or the display awake: it plays, records, is in a call, downloads or exports
    int tools;           // programs it started that are not part of it, such as node or git
    char tool_names[64]; // "node, git"; cut short if there are many
} AppUse;

void apps_sample(AppUse *apps, int count);

#endif
