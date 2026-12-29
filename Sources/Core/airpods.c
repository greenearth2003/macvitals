// What macOS knows about AirPods, from system_profiler. That needs no permission for Bluetooth, but it only has the
// battery while they are connected to this Mac. The case joins in while it is open with a bud in it.

#include "airpods.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <os/lock.h>
#include <stdio.h>
#include <string.h>

enum { LEFT, RIGHT, BOX, WHOLE, PARTS };

// Bluetooth product numbers, from appledb.dev.
static const char *model_name(int product) {
    static const struct { int product; const char *name; } models[] = {
        {0x2002, "AirPods"}, {0x200F, "AirPods 2"}, {0x2013, "AirPods 3"}, {0x2019, "AirPods 4"}, {0x201B, "AirPods 4 ANC"},
        {0x2030, "AirPods 5"}, {0x2036, "AirPods 5"}, {0x200E, "AirPods Pro"}, {0x2014, "AirPods Pro 2"}, {0x2024, "AirPods Pro 2 USB-C"},
        {0x2027, "AirPods Pro 3"}, {0x200A, "AirPods Max"}, {0x201F, "AirPods Max USB-C"}, {0x202D, "AirPods Max 2"},
    };
    for (size_t i = 0; i < sizeof models / sizeof *models; i++) if (models[i].product == product) return models[i].name;
    return NULL;
}

static bool copy_string(CFDictionaryRef d, CFStringRef key, char *out, size_t size) {
    CFStringRef v = CFDictionaryGetValue(d, key);
    out[0] = 0;
    return v && CFGetTypeID(v) == CFStringGetTypeID() && CFStringGetCString(v, out, (CFIndex)size, kCFStringEncodingUTF8);
}

static int percent(CFDictionaryRef d, CFStringRef key) {
    char s[16];
    int n;
    return copy_string(d, key, s, sizeof s) && sscanf(s, "%d", &n) == 1 && n >= 0 && n <= 100 ? n : -1;
}

static CFTypeRef only(CFTypeRef v, CFTypeID type) { return v && CFGetTypeID(v) == type ? v : NULL; }

// The report is a list of sections with a list of controllers. Each device is a dictionary with its name as the only key.
static int parse(CFPropertyListRef report, AirPods out[MAX_AIRPODS]) {
    int n = 0;
    CFArrayRef sections = only(report, CFArrayGetTypeID());
    CFDictionaryRef section = sections && CFArrayGetCount(sections) ? only(CFArrayGetValueAtIndex(sections, 0), CFDictionaryGetTypeID()) : NULL;
    CFArrayRef controllers = section ? only(CFDictionaryGetValue(section, CFSTR("_items")), CFArrayGetTypeID()) : NULL;
    for (CFIndex c = 0; controllers && c < CFArrayGetCount(controllers); c++) {
        CFDictionaryRef controller = only(CFArrayGetValueAtIndex(controllers, c), CFDictionaryGetTypeID());
        for (int connected = 1; controller && connected >= 0; connected--) {
            CFArrayRef devices = only(CFDictionaryGetValue(controller, connected ? CFSTR("device_connected") : CFSTR("device_not_connected")), CFArrayGetTypeID());
            for (CFIndex i = 0; devices && i < CFArrayGetCount(devices) && n < MAX_AIRPODS; i++) {
                CFDictionaryRef entry = only(CFArrayGetValueAtIndex(devices, i), CFDictionaryGetTypeID());
                const void *key, *value;
                if (!entry || CFDictionaryGetCount(entry) != 1) continue;
                CFDictionaryGetKeysAndValues(entry, &key, &value);
                CFDictionaryRef d = only(value, CFDictionaryGetTypeID());
                char vendor[16], product[16];
                int number;
                if (!d || !only(key, CFStringGetTypeID()) || !copy_string(d, CFSTR("device_vendorID"), vendor, sizeof vendor) || strcasecmp(vendor, "0x004C")
                    || !copy_string(d, CFSTR("device_productID"), product, sizeof product) || sscanf(product, "%i", &number) != 1 || number >> 8 != 0x20) continue;
                AirPods *a = &out[n++];
                *a = (AirPods){.connected = connected, .minutes = -1, .left = percent(d, CFSTR("device_batteryLevelLeft")), .right = percent(d, CFSTR("device_batteryLevelRight")),
                               .box = percent(d, CFSTR("device_batteryLevelCase")), .whole = percent(d, CFSTR("device_batteryLevelMain"))};
                if (!CFStringGetCString(key, a->name, sizeof a->name, kCFStringEncodingUTF8)) a->name[0] = 0;
                copy_string(d, CFSTR("device_serialNumber"), a->serial, sizeof a->serial);
                const char *model = model_name(number);
                strlcpy(a->model, model ? model : a->name, sizeof a->model);
            }
        }
    }
    return n;
}

// macOS does not say what is charging, so a level that rises has to show it. `from` is the level right after the first
// rise, because the one before it may already have been there for a while.
typedef struct { bool known; int from, last; double since, rose; } Climb;

// Follows one level. Returns whether it is charging, and in `minutes` how long until it is full, or -1 while that is
// unknown. The last fifth goes at about half the pace.
static bool follow(Climb *c, int level, double now, int *minutes) {
    enum { FORGET = 600 };
    *minutes = -1;
    if (level < 0 || !c->known || level < c->last || (c->since && now - c->rose > FORGET)) {
        *c = (Climb){.known = level >= 0, .last = level};
        return false;
    }
    if (level > c->last) {
        if (!c->since) c->from = level, c->since = now;
        c->last = level, c->rose = now;
    }
    if (!c->since || level == 100) return false;
    if (c->last - c->from >= 2) {
        double pace = (c->last - c->from) / (c->rose - c->since) * 60;  // percent per minute
        double left = (level < 80 ? 80 - level + 40 : (100 - level) * 2) / pace;
        *minutes = left < 1 ? 1 : (int)(left + 0.5);
    }
    return true;
}

static struct { AirPods pods; Climb climb[PARTS]; } known[MAX_AIRPODS];
static int nknown;

// Takes in a new report. Levels of AirPods that have left stay, with the time they were last seen.
static void update(const AirPods *found, int n, double now) {
    typeof(known[0]) next[MAX_AIRPODS];
    memset(next, 0, sizeof next);
    for (int i = 0; i < n; i++) {
        next[i].pods = found[i];
        AirPods *a = &next[i].pods;
        for (int k = 0; k < nknown; k++) {
            if (strcmp(known[k].pods.name, a->name) || strcmp(known[k].pods.serial, a->serial)) continue;
            const AirPods *old = &known[k].pods;
            if (a->connected) memcpy(next[i].climb, known[k].climb, sizeof next[i].climb);
            else a->left = old->left, a->right = old->right, a->box = old->box, a->whole = old->whole, a->seen = old->seen;
        }
        if (!a->connected) continue;
        const int level[PARTS] = {[LEFT] = a->left, [RIGHT] = a->right, [BOX] = a->box, [WHOLE] = a->whole};
        bool *up[PARTS] = {[LEFT] = &a->left_up, [RIGHT] = &a->right_up, [BOX] = &a->box_up, [WHOLE] = &a->whole_up};
        for (int p = 0; p < PARTS; p++) {
            int minutes;
            if (level[p] >= 0) a->seen = now;
            *up[p] = follow(&next[i].climb[p], level[p], now, &minutes);
            if (minutes > a->minutes) a->minutes = minutes;
        }
    }
    memcpy(known, next, sizeof known);
    nknown = n;
}

static int ask(AirPods out[MAX_AIRPODS]) {
    FILE *f = popen("/usr/sbin/system_profiler -xml SPBluetoothDataType 2>/dev/null", "r");
    if (!f) return -1;
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    UInt8 buf[4096];
    for (size_t n; (n = fread(buf, 1, sizeof buf, f));) CFDataAppendBytes(data, buf, (CFIndex)n);
    pclose(f);
    CFPropertyListRef report = CFPropertyListCreateWithData(NULL, data, kCFPropertyListImmutable, NULL, NULL);
    CFRelease(data);
    if (!report) return -1;
    int n = parse(report, out);
    CFRelease(report);
    return n;
}

int airpods_get(AirPods out[MAX_AIRPODS], double now) {
    enum { EVERY = 20 };
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    static double asked = -EVERY;
    static bool asking;
    os_unfair_lock_lock(&lock);
    int n = nknown;
    for (int i = 0; i < n; i++) out[i] = known[i].pods;
    bool ask_now = !asking && now - asked >= EVERY;
    if (ask_now) asking = true, asked = now;
    os_unfair_lock_unlock(&lock);
    if (ask_now) dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        AirPods found[MAX_AIRPODS];
        int count = ask(found);
        os_unfair_lock_lock(&lock);
        if (count >= 0) update(found, count, now);
        asking = false;
        os_unfair_lock_unlock(&lock);
    });
    return n;
}
