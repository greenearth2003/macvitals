// How much each open app takes, together with everything that it runs.
// Not thread-safe: call it from the thread that calls vitals.h.
#ifndef APPS_H
#define APPS_H

#include <stdbool.h>

// Why an app keeps the Mac awake, which also means that it should not be disturbed.
enum { AWAKE_SOUND = 1, AWAKE_MICROPHONE = 2, AWAKE_SCREEN = 4, AWAKE_OTHER = 8 };

typedef struct {
    int pid;             // set by the caller: the process of the app itself
    int processes;       // 0 if the app is gone
    double memory;       // bytes, counted as in Activity Monitor
    double seconds;      // of processor time since the last call
    long opened;         // Unix time
    bool terminal;       // a terminal is open in it, so something may be running there
    int awake;           // AWAKE_ bits
    char awake_for[64];  // for AWAKE_OTHER: what the app itself gives as the reason, such as "Downloading"
    double demand;       // how many cores the hungriest of its processes could use, whether it got them or not
    int tools;           // programs it started that are not part of it, such as node or git
    char tool_names[64]; // "node, git"; cut short if there are many
} AppUse;

void apps_sample(AppUse *apps, int count);

// Keeps an app and everything it runs on the efficiency cores. Processes that start later are missed until
// the next call, so repeat it after each sample. macOS has no setting between this and full speed.
void apps_slow(int app);
// Gives an app and everything it runs all cores back.
void apps_free(int app);

#endif
