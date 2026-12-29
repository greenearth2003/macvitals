// Over plain USB every iPhone is just an "iPhone". The rest comes from MobileDevice, the framework behind the Finder and
// Xcode. It works as a normal user. Only the model and the state of the battery are read, and nothing is written. The
// battery needs a device that trusts this Mac. Asking for that trust is left to macOS.

#include "phone.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <math.h>
#include <os/lock.h>
#include <signal.h>

typedef const void *Device;
static CFArrayRef (*list_devices)(void);
static int (*interface_type)(Device), (*usb_location)(Device), (*connect_to)(Device), (*disconnect_from)(Device),
           (*is_paired)(Device), (*validate_pairing)(Device), (*start_session)(Device), (*stop_session)(Device);
static CFTypeRef (*copy_value)(Device, CFStringRef domain, CFStringRef key);
typedef void *Service;
static int (*start_service)(Device, CFStringRef name, CFDictionaryRef options, Service *), (*send_message)(Service, CFPropertyListRef, CFPropertyListFormat),
           (*receive_message)(Service, CFPropertyListRef *, CFPropertyListFormat *);
static void (*close_service)(Service);

// Loaded only once there is something to ask, because it takes 3 MB.
static bool load(void) {
    static dispatch_once_t once;
    static bool ok;
    dispatch_once(&once, ^{
        void *lib = dlopen("/System/Library/PrivateFrameworks/MobileDevice.framework/MobileDevice", RTLD_LAZY);
        const struct { void *into; const char *name; } wanted[] = {
            {&list_devices, "AMDCreateDeviceList"}, {&interface_type, "AMDeviceGetInterfaceType"}, {&usb_location, "AMDeviceUSBLocationID"},
            {&connect_to, "AMDeviceConnect"}, {&disconnect_from, "AMDeviceDisconnect"}, {&is_paired, "AMDeviceIsPaired"},
            {&validate_pairing, "AMDeviceValidatePairing"}, {&start_session, "AMDeviceStartSession"}, {&stop_session, "AMDeviceStopSession"},
            {&copy_value, "AMDeviceCopyValue"}, {&start_service, "AMDeviceSecureStartService"}, {&send_message, "AMDServiceConnectionSendMessage"},
            {&receive_message, "AMDServiceConnectionReceiveMessage"}, {&close_service, "AMDServiceConnectionInvalidate"},
        };
        ok = lib;
        for (size_t i = 0; ok && i < sizeof wanted / sizeof *wanted; i++) ok = (*(void **)wanted[i].into = dlsym(lib, wanted[i].name));
    });
    return ok;
}

// A lithium battery takes a steady current at first and less and less towards the end. The most it takes falls in a
// straight line, to 8% of its capacity per hour when full. That gives an iPhone on a fast charger its usual hour for
// the last fifth, and hardly slows down one on a weak charger before 90%.
int phone_minutes_to_full(double level, double full_mah, double milliamps) {
    const double end = 0.08, slope = 1.85;  // in capacities per hour
    double current = full_mah > 0 ? milliamps / full_mah : 0;
    if (current < 0.02 || level < 0) return -1;
    if (level >= 1) return 0;
    double bend = current > end ? 1 - (current - end) / slope : 1;  // from here on the battery sets the pace
    double hours = level < bend ? (bend - level) / current : 0;
    if (current > end) hours += log((end + slope * (1 - fmax(level, bend))) / end) / slope;
    return (int)lround(hours * 60);
}

static double entry(CFTypeRef dict, CFStringRef key) {
    CFTypeRef v = dict && CFGetTypeID(dict) == CFDictionaryGetTypeID() ? CFDictionaryGetValue(dict, key) : NULL;
    double n = -1;
    if (v && CFGetTypeID(v) == CFNumberGetTypeID()) CFNumberGetValue(v, kCFNumberDoubleType, &n);
    return n;
}

// The battery driver of the device knows milliamps and milliamp-hours. Its own estimate of the time left is no use.
static void read_time_left(Device device, Phone *p) {
    Service service = NULL;
    if (start_service(device, CFSTR("com.apple.mobile.diagnostics_relay"), NULL, &service) || !service) return;
    const void *keys[] = {CFSTR("Request"), CFSTR("EntryClass")}, *values[] = {CFSTR("IORegistry"), CFSTR("IOPMPowerSource")};
    CFDictionaryRef question = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFPropertyListRef answer = NULL;
    if (!send_message(service, question, kCFPropertyListXMLFormat_v1_0) && !receive_message(service, &answer, NULL) && answer) {
        CFTypeRef d = answer;
        CFStringRef path[] = {CFSTR("Diagnostics"), CFSTR("IORegistry")};
        for (int i = 0; d && i < 2; i++) d = CFGetTypeID(d) == CFDictionaryGetTypeID() ? CFDictionaryGetValue(d, path[i]) : NULL;
        p->minutes = phone_minutes_to_full(p->battery / 100.0, entry(d, CFSTR("AppleRawMaxCapacity")), entry(d, CFSTR("InstantAmperage")));
    }
    if (answer) CFRelease(answer);
    CFRelease(question);
    close_service(service);
    CFRelease(service);
}

static void read_battery(Device device, Phone *p) {
    p->locked = !is_paired(device) || validate_pairing(device) || start_session(device);
    if (p->locked) return;
    CFDictionaryRef all = copy_value(device, CFSTR("com.apple.mobile.battery"), NULL);
    if (all && CFGetTypeID(all) == CFDictionaryGetTypeID()) {
        CFTypeRef percent = CFDictionaryGetValue(all, CFSTR("BatteryCurrentCapacity")), charging = CFDictionaryGetValue(all, CFSTR("BatteryIsCharging"));
        int n;
        if (percent && CFGetTypeID(percent) == CFNumberGetTypeID() && CFNumberGetValue(percent, kCFNumberIntType, &n) && n >= 0 && n <= 100) p->battery = n;
        p->charging = charging && CFGetTypeID(charging) == CFBooleanGetTypeID() && CFBooleanGetValue(charging);
    }
    if (all) CFRelease(all);
    if (p->charging && p->battery >= 0) read_time_left(device, p);
    stop_session(device);
}

static Phone ask(uint32_t location) {
    enum { USB = 1 };  // the same device can be on the list a second time, over Wi-Fi
    Phone p = {.battery = -1, .minutes = -1};
    // Writing to a device that has just been unplugged must not end the program.
    sigset_t broken, before, waiting;
    sigemptyset(&broken), sigaddset(&broken, SIGPIPE);
    pthread_sigmask(SIG_BLOCK, &broken, &before);
    CFArrayRef devices = load() ? list_devices() : NULL;
    for (CFIndex i = 0; devices && i < CFArrayGetCount(devices); i++) {
        Device device = CFArrayGetValueAtIndex(devices, i);
        if (interface_type(device) != USB || (uint32_t)usb_location(device) != location || connect_to(device)) continue;
        CFTypeRef name = copy_value(device, NULL, CFSTR("MarketingName"));
        if (name && CFGetTypeID(name) == CFStringGetTypeID() && !CFStringGetCString(name, p.model, sizeof p.model, kCFStringEncodingUTF8)) p.model[0] = 0;
        if (name) CFRelease(name);
        read_battery(device, &p);
        disconnect_from(device);
        break;
    }
    if (devices) CFRelease(devices);
    int caught;
    if (!sigpending(&waiting) && sigismember(&waiting, SIGPIPE)) sigwait(&broken, &caught);
    pthread_sigmask(SIG_SETMASK, &before, NULL);
    return p;
}

// The charging current jumps around, so the moment it will be full moves only part of the way to each new estimate.
static double settle(double full_at, double now, int minutes) {
    double estimate = now + minutes * 60;
    return minutes < 0 ? 0 : full_at < now ? estimate : full_at + (estimate - full_at) * 0.3;
}

Phone phone_get(uint64_t id, uint32_t location, double now) {
    enum { EVERY = 60, RETRY = 5 };
    static struct { uint64_t id; double asked, seen, full_at; Phone phone; } known[8];
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    static bool asking;
    os_unfair_lock_lock(&lock);
    int slot = 0;
    for (int i = 0; i < 8; i++) {
        if (known[i].id == id) { slot = i; break; }
        if (known[i].seen < known[slot].seen) slot = i;
    }
    if (known[slot].id != id) known[slot].id = id, known[slot].asked = -EVERY, known[slot].full_at = 0, known[slot].phone = (Phone){.battery = -1, .minutes = -1};
    known[slot].seen = now;
    Phone p = known[slot].phone;
    bool ask_now = !asking && now - known[slot].asked >= (p.battery < 0 ? RETRY : EVERY);
    if (ask_now) asking = true, known[slot].asked = now;
    os_unfair_lock_unlock(&lock);
    if (ask_now) dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        Phone new = ask(location);
        os_unfair_lock_lock(&lock);
        asking = false;
        if (known[slot].id == id) {
            if (!new.model[0]) memcpy(new.model, known[slot].phone.model, sizeof new.model);
            double full_at = known[slot].full_at = settle(known[slot].full_at, now, new.minutes);
            if (full_at > 0) new.minutes = (int)((full_at - now) / 60 + 0.5);
            known[slot].phone = new;
        }
        os_unfair_lock_unlock(&lock);
    });
    return p;
}
