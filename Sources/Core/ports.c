// Everything here works as a normal user:
//
//   which ports, what is attached   IORegistry (IOPort, IOUSBHostDevice, IOPortTransportStateDisplayPort)
//   an HDMI port                    the device tree, or the display plugged into it: it has no IOPort
//   volts and amps to a device      AppleSMC, keys D1JV and D1JI for the first port controller
//   volts and amps from a charger   AppleSMC, keys VD0R and ID0R; AC-W is the port controller in use
//   bytes through a port            IOReport, counters of the USB-C controllers (ATC0 is the first)
//   bytes of one device             IORegistry for storage, sysctl for network adapters
//   model and battery of an iPhone  MobileDevice, see phone.c
//   model and battery of AirPods    system_profiler, see airpods.c

#include "ports.h"

#include "ioreport.h"
#include "phone.h"
#include "smc.h"
#include "vitals.h"

#include <IOKit/IOKitLib.h>
#include <net/if.h>
#include <net/if_mib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/sysctl.h>

Port ports[MAX_PORTS];
PortDevice port_devices[MAX_DEVICES];
int nports, nport_devices;
AirPods airpods[MAX_AIRPODS];
int nairpods;

// What is needed to find a port's readings, next to `ports`.
static struct {
    io_service_t service;  // 0 for ports that say nothing themselves: HDMI, and USB-A on some Macs
    io_string_t path;
    int smc;         // 1 for the keys D1.., or 0 if unknown
    int controller;  // 0 for ATC0, or -1
    int type;        // as in ParentPortType
} wiring[MAX_PORTS];

// ---------------------------------------------------------------- registry helpers

static int64_t number(io_registry_entry_t e, const char *key, int64_t missing) {
    CFStringRef name = CFStringCreateWithCString(NULL, key, kCFStringEncodingUTF8);
    CFTypeRef v = IORegistryEntryCreateCFProperty(e, name, NULL, 0);
    CFRelease(name);
    int64_t n = missing;
    if (v && CFGetTypeID(v) == CFBooleanGetTypeID()) n = CFBooleanGetValue(v);
    else if (v && CFGetTypeID(v) == CFNumberGetTypeID()) CFNumberGetValue(v, kCFNumberSInt64Type, &n);
    if (v) CFRelease(v);
    return n;
}

// A device chooses its own name, and in a terminal control characters in it would be commands.
static void make_printable(char *s) {
    for (unsigned char *c = (unsigned char *)s; *c; c++) {
        if (*c < 0x20 || *c == 0x7f) *c = ' ';
        else if (c[0] == 0xc2 && c[1] >= 0x80 && c[1] < 0xa0) c[0] = c[1] = ' ';  // the second set, in UTF-8
    }
}

static bool copy_text(CFTypeRef v, char *buf, size_t size) {
    buf[0] = 0;
    if (v && CFGetTypeID(v) == CFStringGetTypeID()) CFStringGetCString(v, buf, (CFIndex)size, kCFStringEncodingUTF8);
    else if (v && CFGetTypeID(v) == CFDataGetTypeID()) {  // device tree strings
        size_t n = (size_t)CFDataGetLength(v);
        if (n >= size) n = size - 1;
        memcpy(buf, CFDataGetBytePtr(v), n);
        buf[n] = 0;
    }
    make_printable(buf);
    return buf[0] != 0;
}

static bool text(io_registry_entry_t e, const char *key, char *buf, size_t size) {
    CFStringRef name = CFStringCreateWithCString(NULL, key, kCFStringEncodingUTF8);
    CFTypeRef v = IORegistryEntryCreateCFProperty(e, name, NULL, 0);
    CFRelease(name);
    bool found = copy_text(v, buf, size);
    if (v) CFRelease(v);
    return found;
}

// Looks at the entry and then at its parents, nearest first.
static CFTypeRef inherited(io_registry_entry_t e, CFStringRef key) {
    return IORegistryEntrySearchCFProperty(e, kIOServicePlane, key, NULL, kIORegistryIterateRecursively | kIORegistryIterateParents);
}
static int64_t inherited_number(io_registry_entry_t e, CFStringRef key, int64_t missing) {
    CFTypeRef v = inherited(e, key);
    int64_t n = missing;
    if (v && CFGetTypeID(v) == CFNumberGetTypeID()) CFNumberGetValue(v, kCFNumberSInt64Type, &n);
    else if (v && CFGetTypeID(v) == CFBooleanGetTypeID()) n = CFBooleanGetValue(v);
    if (v) CFRelease(v);
    return n;
}
static bool inherited_text(io_registry_entry_t e, CFStringRef key, char *buf, size_t size) {
    CFTypeRef v = inherited(e, key);
    bool found = copy_text(v, buf, size);
    if (v) CFRelease(v);
    return found;
}

// ---------------------------------------------------------------- finding the ports

static char digit(int i) { return "0123456789ABCDEF"[i & 15]; }

// The controller of a port and its SMC keys share a UUID.
static int smc_index(io_service_t port) {
    char uuid[48];
    if (!inherited_text(port, CFSTR("UUID"), uuid, sizeof uuid)) return 0;
    uint8_t want[16], have[32];
    int n = 0;
    for (const char *c = uuid; *c && n < 16; c += *c == '-' ? 1 : 2)
        if (*c != '-') {
            unsigned byte;
            if (sscanf(c, "%2x", &byte) != 1) return 0;
            want[n++] = (uint8_t)byte;
        }
    if (n < 16) return 0;
    for (int i = 1; i <= 15; i++) {
        char key[5] = {'D', digit(i), 'U', 'I', 0};
        if (smc_bytes(smc_code(key), have) == 16 && !memcmp(want, have, 16)) return i;
    }
    return 0;
}

static bool lists(io_service_t port, const char *property, const char *transport) {
    CFStringRef key = CFStringCreateWithCString(NULL, property, kCFStringEncodingUTF8), want = CFStringCreateWithCString(NULL, transport, kCFStringEncodingUTF8);
    CFArrayRef list = IORegistryEntryCreateCFProperty(port, key, NULL, 0);
    bool found = list && CFGetTypeID(list) == CFArrayGetTypeID() && CFArrayContainsValue(list, CFRangeMake(0, CFArrayGetCount(list)), want);
    if (list) CFRelease(list);
    CFRelease(key), CFRelease(want);
    return found;
}

static bool lid;  // a MacBook

// MagSafe, USB-C, USB-A, HDMI, others. Among equals on a MacBook left before right, then from the screen outward:
// "rear" before "front" in the words of macOS. The numbers of macOS do not follow that, on a MacBook Air M4 port 1 is the
// front one, so they only decide where the words are missing. A MacBook Neo has its USB 3 port next to the screen and
// its USB 2 port further out. On other Macs the back comes before the front.
static int rank(const Port *p) {
    static const char *order[] = {"MagSafe", "USB-C", "USB-A", "HDMI"};
    int kind = 0;
    while (kind < 4 && strncmp(p->type, order[kind], strlen(order[kind]))) kind++;
    return kind * 1000 + (strstr(p->place, "right") ? lid ? 400 : 100 : 0) + (strstr(p->place, "front") ? 200 : 0)
         + (!strcmp(p->link, "USB 2") ? 50 : 0) + p->number;
}

// Says where the ports of a MacBook are, once they are in order. Where macOS says nothing: every MacBook with Apple
// silicon has MagSafe and the first two USB-C ports on the left, and everything else on the right.
// Other Macs keep the words of macOS.
static void place_ports(void) {
    if (!lid) return;
    const char *side[MAX_PORTS];
    for (int i = 0; i < nports; i++) {
        const Port *p = &ports[i];
        bool known = strstr(p->place, "left") || strstr(p->place, "right");
        bool left = known ? strstr(p->place, "left") != NULL : p->magsafe || (!strcmp(p->type, "USB-C") && p->number <= 2);
        side[i] = left ? "left" : "right";
    }
    for (int i = 0; i < nports; i++) {
        int before = 0, after = 0;
        for (int j = 0; j < nports; j++) if (j != i && !strcmp(ports[j].type, ports[i].type) && side[j] == side[i]) j < i ? before++ : after++;
        const char *end = !before == !after ? "" : before ? ", far from screen" : ", near screen";
        snprintf(ports[i].place, sizeof ports[i].place, "%s%s", side[i], end);
    }
}

// USB ports are numbered from 1 in the order they are shown. Others get a number only if there are several.
static void name_ports(void) {
    for (int i = 0; i < nports; i++) {
        int nth = 1, same = 0;
        for (int j = 0; j < nports; j++) if (!strcmp(ports[j].type, ports[i].type)) same++, nth += j < i;
        const char *type = ports[i].magsafe ? "MagSafe" : ports[i].type;  // the 3 in "MagSafe 3" would look like such a number
        if (same > 1 || !strncmp(type, "USB", 3)) snprintf(ports[i].name, sizeof ports[i].name, "%s %d", type, nth);
        else strlcpy(ports[i].name, type, sizeof ports[i].name);
    }
}

static int find_port(int type, int number) {
    for (int i = 0; i < nports; i++) if (wiring[i].type == type && ports[i].number == number) return i;
    return -1;
}

// A port that turned up. Goes last, because devices refer to ports by index.
static int add_port(uint64_t id, const char *type, int code, int number) {
    if (nports == MAX_PORTS) return -1;
    int i = nports++;
    memset(&wiring[i], 0, sizeof wiring[i]);
    wiring[i].type = code, wiring[i].controller = -1;
    ports[i] = (Port){.id = id, .number = number, .out_w = NONE, .out_v = NONE, .out_a = NONE, .in_w = NONE, .in_v = NONE, .in_a = NONE,
                      .in_max_w = NONE, .in_max_v = NONE, .in = NONE, .out = NONE};
    strlcpy(ports[i].type, type, sizeof ports[i].type);
    place_ports();
    name_ports();
    return i;
}

#define HDMI 6  // the port type in the device tree

static void find_ports(void) {
    static bool done;
    if (done) return;
    done = true;
    io_service_t power = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"));
    lid = power && number(power, "AppleClamshellState", -1) >= 0;
    if (power) IOObjectRelease(power);
    io_iterator_t it;
    if (!IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOPort"), &it)) {
        for (io_service_t e; (e = IOIteratorNext(it));) {
            Port p = {.number = (int)number(e, "PortNumber", 0)};
            if (nports == MAX_PORTS || !text(e, "PortTypeDescription", p.type, sizeof p.type) || !number(e, "BuiltIn", 1)) {
                IOObjectRelease(e);
                continue;
            }
            p.magsafe = !strncmp(p.type, "MagSafe", 7);
            inherited_text(e, CFSTR("port-location"), p.place, sizeof p.place);
            const char *links[][2] = {{"CIO", "Thunderbolt"}, {"USB3", "USB 3"}, {"USB2", "USB 2"}};
            for (int i = 0; i < 3 && !p.link[0]; i++) if (lists(e, "TransportsSupported", links[i][0])) strlcpy(p.link, links[i][1], sizeof p.link);
            IORegistryEntryGetRegistryEntryID(e, &p.id);
            int at = nports++;
            for (; at > 0 && rank(&ports[at - 1]) > rank(&p); at--) ports[at] = ports[at - 1], wiring[at] = wiring[at - 1];
            ports[at] = p;
            wiring[at].service = e;
            wiring[at].smc = smc_index(e);
            wiring[at].controller = p.magsafe ? -1 : (int)inherited_number(e, CFSTR("RID"), -1);
            wiring[at].type = (int)number(e, "PortType", -1);
            if (IORegistryEntryGetPath(e, kIOServicePlane, wiring[at].path)) wiring[at].path[0] = 0;
        }
        IOObjectRelease(it);
    }
    for (int i = 1; i <= 2; i++) {
        char name[16];
        snprintf(name, sizeof name, "port-hdmi-%d", i);
        io_service_t e = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching(name));
        uint64_t id = 0;
        if (e && !IORegistryEntryGetRegistryEntryID(e, &id) && find_port(HDMI, i) < 0) add_port(id, "HDMI", HDMI, i);
        if (e) IOObjectRelease(e);
    }
    place_ports();
    name_ports();
}

// ---------------------------------------------------------------- bytes through each port

#define MAX_CONTROLLERS 16

// The controllers count what they read from memory (data leaving the Mac) and write to it (data arriving).
// Returns a bit for each controller that has counters.
static uint32_t controller_bytes(double in[MAX_CONTROLLERS], double out[MAX_CONTROLLERS]) {
    static IOReportSub sub;
    static CFMutableDictionaryRef channels;
    static bool tried;
    if (!tried) {
        tried = true;
        if (!IOReportCopyChannelsInGroup || !IOReportCreateSubscription) return 0;
        CFDictionaryRef all = IOReportCopyChannelsInGroup(CFSTR("AMC Stats"), CFSTR("Perf Counters"), 0, 0, 0);
        CFArrayRef list = all ? CFDictionaryGetValue(all, CFSTR("IOReportChannels")) : NULL;
        if (list) {
            CFMutableArrayRef kept = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
            for (CFIndex i = 0; i < CFArrayGetCount(list); i++) {
                CFStringRef name = IOReportChannelGetChannelName(CFArrayGetValueAtIndex(list, i));
                // "AF" is the bus between the controllers and memory; "DCS" would miss what a cache absorbs.
                if (name && CFStringHasPrefix(name, CFSTR("ATC")) && CFStringFind(name, CFSTR(" AF "), 0).length) CFArrayAppendValue(kept, CFArrayGetValueAtIndex(list, i));
            }
            if (CFArrayGetCount(kept)) {
                CFMutableDictionaryRef wanted = CFDictionaryCreateMutableCopy(NULL, 0, all);
                CFDictionarySetValue(wanted, CFSTR("IOReportChannels"), kept);
                sub = IOReportCreateSubscription(NULL, wanted, &channels, 0, NULL);
                CFRelease(wanted);
            }
            CFRelease(kept);
        }
        if (all) CFRelease(all);
    }
    CFDictionaryRef now = sub ? IOReportCreateSamples(sub, channels, NULL) : NULL;
    if (!now) return 0;
    uint32_t found = 0;
    CFArrayRef list = CFDictionaryGetValue(now, CFSTR("IOReportChannels"));
    for (CFIndex i = 0; list && i < CFArrayGetCount(list); i++) {
        CFDictionaryRef channel = CFArrayGetValueAtIndex(list, i);
        char name[48] = "";
        int n;
        CFStringGetCString(IOReportChannelGetChannelName(channel), name, sizeof name, kCFStringEncodingUTF8);
        if (sscanf(name, "ATC%d ", &n) != 1 || n < 0 || n >= MAX_CONTROLLERS) continue;
        double bytes = IOReportSimpleGetIntegerValue(channel, 0);
        found |= 1u << n;
        size_t end = strlen(name);
        if (end > 3 && !strcmp(name + end - 3, " WR")) in[n] += bytes;
        if (end > 3 && !strcmp(name + end - 3, " RD")) out[n] += bytes;
    }
    CFRelease(now);
    return found;
}

// Bytes per second since the last time each controller was read. A failed reading leaves the totals alone.
static void set_port_rates(uint32_t found, const double in[MAX_CONTROLLERS], const double out[MAX_CONTROLLERS], double now) {
    static double last_in[MAX_CONTROLLERS], last_out[MAX_CONTROLLERS], last[MAX_CONTROLLERS];
    for (int i = 0; i < nports; i++) {
        int c = wiring[i].controller;
        ports[i].in = ports[i].out = NONE;
        if (c < 0 || c >= MAX_CONTROLLERS || !(found >> c & 1)) continue;
        double dt = now - last[c];
        ports[i].in = last[c] && dt > 0 && in[c] >= last_in[c] ? (in[c] - last_in[c]) / dt : 0;
        ports[i].out = last[c] && dt > 0 && out[c] >= last_out[c] ? (out[c] - last_out[c]) / dt : 0;
    }
    for (int c = 0; c < MAX_CONTROLLERS; c++) if (found >> c & 1) last_in[c] = in[c], last_out[c] = out[c], last[c] = now;
}

// ---------------------------------------------------------------- one port

static double positive(double v) { return v > 0 ? v : 0; }

static void sample_port(int i, int charging) {
    Port *p = &ports[i];
    io_service_t e = wiring[i].service;
    p->connected = e && number(e, "ConnectionActive", 0);
    p->wet = e && number(e, "LDCM_LiquidDetected", 0);
    p->waiting = e && number(e, "UserAuthorizationPending", 0);
    p->charging = false;
    p->out_w = p->out_v = p->out_a = p->in_w = p->in_v = p->in_a = p->in_max_w = p->in_max_v = NONE;
    if (!wiring[i].smc) return;
    char volts[5] = {'D', digit(wiring[i].smc), 'J', 'V', 0}, amps[5] = {'D', digit(wiring[i].smc), 'J', 'I', 0};
    double v, a;
    if (!p->magsafe && smc_float(smc_code(volts), &v) && smc_float(smc_code(amps), &a)) {
        p->out_v = positive(v), p->out_a = positive(a);
        p->out_w = p->out_v * p->out_a;
    }
    if (wiring[i].smc != charging) return;
    p->charging = p->connected = true;
    if (smc_float(smc_code("VD0R"), &v) && smc_float(smc_code("ID0R"), &a)) {
        p->in_v = positive(v), p->in_a = positive(a);
        p->in_w = p->in_v * p->in_a;
    }
}

// ---------------------------------------------------------------- devices

static PortDevice *add_device(int port, uint64_t id, DeviceKind kind) {
    if (nport_devices == MAX_DEVICES) return NULL;
    PortDevice *d = &port_devices[nport_devices++];
    *d = (PortDevice){.port = port, .id = id, .kind = kind, .link = NONE, .in = NONE, .out = NONE, .product = -1, .serial = -1, .battery = -1, .minutes = -1, .airpods = -1};
    return d;
}

static void add_charger(int port) {
    PortDevice *d = add_device(port, ports[port].id, DEVICE_CHARGER);
    io_service_t e = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"));
    if (!d || !e) return;
    CFDictionaryRef a = IORegistryEntryCreateCFProperty(e, CFSTR("AdapterDetails"), NULL, 0);
    int64_t mv, ma;
    if (a && CFGetTypeID(a) == CFDictionaryGetTypeID()) {
        copy_text(CFDictionaryGetValue(a, CFSTR("Name")), d->name, sizeof d->name);
        copy_text(CFDictionaryGetValue(a, CFSTR("Manufacturer")), d->maker, sizeof d->maker);
        if (dict_num(a, CFSTR("AdapterVoltage"), &mv) && dict_num(a, CFSTR("Current"), &ma) && mv > 0 && ma > 0)
            ports[port].in_max_v = mv / 1e3, ports[port].in_max_w = mv * ma / 1e6;
    }
    if (a) CFRelease(a);
    IOObjectRelease(e);
}

static void add_displays(void) {
    io_iterator_t it;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOPortTransportStateDisplayPort"), &it)) return;
    for (io_service_t e; (e = IOIteratorNext(it)); IOObjectRelease(e)) {
        if (!number(e, "Active", 0)) continue;
        // Behind a dock the parent is a port of the dock. Only USB-C ports tell the two apart.
        int type = (int)number(e, "ParentBuiltInPortType", number(e, "ParentPortType", -2));
        int socket = (int)number(e, "ParentBuiltInPortNumber", number(e, "ParentPortNumber", -2));
        int port = find_port(type, socket);
        char name[24];
        if (port < 0 && text(e, "ParentPortTypeDescription", name, sizeof name) && strcmp(name, "USB-C")) port = add_port((uint64_t)(type * 100 + socket), name, type, socket);
        uint64_t id = 0;
        IORegistryEntryGetRegistryEntryID(e, &id);
        PortDevice *d = port < 0 ? NULL : add_device(port, id, DEVICE_DISPLAY);
        if (!d) continue;
        text(e, "ProductName", d->name, sizeof d->name);
        d->product = number(e, "ProductID", -1), d->serial = number(e, "SerialNumber", -1);
        char rate[48];
        double gbps;
        if (text(e, "LinkRateDescription", rate, sizeof rate) && sscanf(rate, "%lf Gbps", &gbps) == 1) d->link = gbps * 1e9 * (double)number(e, "LaneCount", 1);
    }
    IOObjectRelease(it);
}

DeviceKind usb_kind(int device_class, const UsbInterface *list, int n, bool apple_mobile) {
    enum { AUDIO = 1, COMMUNICATION = 2, HID = 3, IMAGE = 6, PRINTER = 7, STORAGE = 8, HUB = 9, VIDEO = 14, BILLBOARD = 17 };
    if (device_class == HUB) return DEVICE_HUB;
    if (apple_mobile) return DEVICE_PHONE;
    bool has[256] = {false}, keyboard = false, mouse = false, network = false;
    for (int i = 0; i < n; i++) {
        has[list[i].class & 255] = true;
        keyboard |= list[i].class == HID && list[i].protocol == 1;
        mouse |= list[i].class == HID && list[i].protocol == 2;
        network |= list[i].class == COMMUNICATION && (list[i].subclass == 6 || list[i].subclass == 13);  // ECM, NCM
    }
    if (has[STORAGE]) return DEVICE_STORAGE;
    if (has[VIDEO]) return DEVICE_CAMERA;    // before audio: webcams have a microphone
    if (has[IMAGE]) return DEVICE_PHONE;     // phones and photo cameras share this class
    if (has[PRINTER]) return DEVICE_PRINTER;
    if (network) return DEVICE_NETWORK;
    if (has[AUDIO]) return DEVICE_AUDIO;     // before input: headsets have buttons
    if (keyboard) return DEVICE_KEYBOARD;
    if (mouse) return DEVICE_MOUSE;
    if (has[HID]) return DEVICE_INPUT;
    if (device_class == BILLBOARD || has[BILLBOARD]) return DEVICE_ADAPTER;
    return DEVICE_OTHER;
}

// Cheap devices leave filler such as "xxxxxxxx" or "0000" here.
static void drop_filler(char *s) {
    while (*s == ' ') memmove(s, s + 1, strlen(s));
    for (size_t n = strlen(s); n && s[n - 1] == ' ';) s[--n] = 0;
    if (strspn(s, (char[]){s[0], 0}) == strlen(s)) s[0] = 0;
}

static bool thunderbolt(int port) { return wiring[port].service && lists(wiring[port].service, "TransportsActive", "CIO"); }

// The port a USB device is on, or -1 if it is built in or macOS does not say.
static int usb_port(io_service_t device) {
    io_string_t path;
    if (inherited_text(device, CFSTR("UsbIOPort"), path, sizeof path))
        for (int i = 0; i < nports; i++) if (!strcmp(path, wiring[i].path)) return i;
    // A dock with a USB controller of its own. With several Thunderbolt devices there is no telling which.
    if (inherited_number(device, CFSTR("IOPCITunnelled"), 0)) {
        int dock = -1, n = 0;
        for (int i = 0; i < nports; i++) if (thunderbolt(i)) dock = i, n++;
        return n == 1 ? dock : -1;
    }
    // Some Macs give their USB-A ports no IOPort. Which of them it is, macOS does not say, so they share one entry.
    enum { TYPE_A = 0, USB3_TYPE_A = 3, CODE = -100 };
    int64_t connector = inherited_number(device, CFSTR("UsbConnector"), -1);
    if (connector != TYPE_A && connector != USB3_TYPE_A) return -1;
    int port = find_port(CODE, 0);
    return port < 0 ? add_port(1, "USB-A", CODE, 0) : port;
}

// The case itself says nothing over the cable but its serial number, which macOS also knows from Bluetooth.
static void add_airpods_case(io_service_t e, PortDevice *d) {
    char serial[32];
    d->kind = DEVICE_AUDIO;
    text(e, "USB Serial Number", serial, sizeof serial);
    for (int i = 0; serial[0] && i < nairpods; i++) {
        AirPods *a = &airpods[i];
        if (strcmp(a->serial, serial)) continue;
        a->wired = true, d->airpods = i, d->battery = a->box, d->charging = a->box_up;
        strlcpy(d->name, a->model, sizeof d->name);
    }
}

static void add_usb(void) {
    io_iterator_t it;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &it)) return;
    for (io_service_t e; (e = IOIteratorNext(it)); IOObjectRelease(e)) {
        int port = usb_port(e);
        if (port < 0) continue;

        UsbInterface list[32];
        int n = 0;
        io_iterator_t children;
        if (!IORegistryEntryGetChildIterator(e, kIOServicePlane, &children)) {
            for (io_service_t c; (c = IOIteratorNext(children)); IOObjectRelease(c))
                if (n < 32 && IOObjectConformsTo(c, "IOUSBHostInterface"))
                    list[n++] = (UsbInterface){(int)number(c, "bInterfaceClass", 0), (int)number(c, "bInterfaceSubClass", 0), (int)number(c, "bInterfaceProtocol", 0)};
            IOObjectRelease(children);
        }
        char name[64];
        uint64_t id = 0;
        text(e, "USB Product Name", name, sizeof name);
        drop_filler(name);
        IORegistryEntryGetRegistryEntryID(e, &id);
        bool mobile = number(e, "idVendor", 0) == 0x05ac && (!strncmp(name, "iPhone", 6) || !strncmp(name, "iPad", 4) || !strncmp(name, "iPod", 4));
        PortDevice *d = add_device(port, id, usb_kind((int)number(e, "bDeviceClass", 0), list, n, mobile));
        if (!d) continue;
        strlcpy(d->name, name, sizeof d->name);
        text(e, "USB Vendor Name", d->maker, sizeof d->maker);
        drop_filler(d->maker);
        double link = (double)number(e, "UsbLinkSpeed", -1);
        d->link = link > 0 ? link : NONE;
        d->location = (uint32_t)number(e, "locationID", 0);
        // After the controller and the port on the Mac, each hub on the way adds a digit.
        for (uint32_t rest = d->location << 12; rest; rest <<= 4) d->depth++;
        if (!strncmp(name, "AirPod", 6)) add_airpods_case(e, d);
        if (!mobile) continue;
        Phone p = phone_get(id, d->location, now_s());
        if (p.model[0]) strlcpy(d->name, p.model, sizeof d->name), make_printable(d->name);
        d->mobile = true, d->battery = p.battery, d->charging = p.charging, d->minutes = p.minutes, d->locked = p.locked;
    }
    IOObjectRelease(it);
}

static PortDevice *device_above(io_service_t e) {
    uint32_t location = (uint32_t)inherited_number(e, CFSTR("locationID"), 0);
    for (int i = 0; location && i < nport_devices; i++) if (port_devices[i].location == location) return &port_devices[i];
    return NULL;
}

// What each device has moved so far, next to `port_devices`. A card reader has a driver for each slot, and a phone
// can have two network interfaces, so they are added up before the rate is worked out.
static struct { bool known; double in, out; } moved[MAX_DEVICES];

static void add_bytes(PortDevice *d, double in, double out) {
    int i = (int)(d - port_devices);
    moved[i].known = true, moved[i].in += in, moved[i].out += out;
}

// The last totals are kept by device, because devices come and go between two samples.
static void set_device_rates(double now) {
    static struct { uint64_t id; double in, out, time; } seen[MAX_DEVICES];
    for (int k = 0; k < nport_devices; k++) {
        if (!moved[k].known) continue;
        PortDevice *d = &port_devices[k];
        int slot = 0;
        for (int i = 0; i < MAX_DEVICES; i++) {
            if (seen[i].id == d->id) { slot = i; break; }
            if (seen[i].time < seen[slot].time) slot = i;
        }
        double in = moved[k].in, out = moved[k].out, dt = now - seen[slot].time;
        bool known = seen[slot].id == d->id && dt > 0 && in >= seen[slot].in && out >= seen[slot].out;
        d->in = known ? (in - seen[slot].in) / dt : 0;
        d->out = known ? (out - seen[slot].out) / dt : 0;
        seen[slot].id = d->id, seen[slot].in = in, seen[slot].out = out, seen[slot].time = now;
    }
}

static void sample_storage(void) {
    io_iterator_t it;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &it)) return;
    for (io_service_t e; (e = IOIteratorNext(it)); IOObjectRelease(e)) {
        PortDevice *d = device_above(e);
        if (!d) continue;
        CFDictionaryRef st = IORegistryEntryCreateCFProperty(e, CFSTR("Statistics"), NULL, 0);
        int64_t in = 0, out = 0;
        dict_num(st, CFSTR("Bytes (Read)"), &in);
        dict_num(st, CFSTR("Bytes (Write)"), &out);
        if (st) CFRelease(st);
        d->kind = DEVICE_STORAGE;
        add_bytes(d, (double)in, (double)out);
    }
    IOObjectRelease(it);
}

static void sample_adapters(void) {
    io_iterator_t it;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IONetworkInterface"), &it)) return;
    for (io_service_t e; (e = IOIteratorNext(it)); IOObjectRelease(e)) {
        char name[32];
        PortDevice *d = device_above(e);
        if (!d || !text(e, "BSD Name", name, sizeof name)) continue;
        int mib[] = {CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, (int)if_nametoindex(name), IFDATA_GENERAL};
        struct ifmibdata data;
        size_t len = sizeof data;
        if (!mib[4] || sysctl(mib, 6, &data, &len, NULL, 0)) continue;
        if (d->kind != DEVICE_PHONE) d->kind = DEVICE_NETWORK;  // a phone can share its connection
        add_bytes(d, (double)data.ifmd_data.ifi_ibytes, (double)data.ifmd_data.ifi_obytes);
    }
    IOObjectRelease(it);
}

// Ports without counters of their own get the sum of the devices that have some.
static void fill_port_rates(void) {
    bool counted[MAX_PORTS];
    for (int i = 0; i < nports; i++) counted[i] = ports[i].in >= 0;
    for (int i = 0; i < nport_devices; i++) {
        Port *p = &ports[port_devices[i].port];
        if (counted[port_devices[i].port] || port_devices[i].in < 0) continue;
        p->in = positive(p->in) + port_devices[i].in;
        p->out = positive(p->out) + port_devices[i].out;
    }
}

// By port: the charger, displays, then USB devices with each hub right before what is plugged into it.
static int in_order(const void *a, const void *b) {
    const PortDevice *x = a, *y = b;
    if (x->port != y->port) return x->port - y->port;
    int first = (y->kind == DEVICE_CHARGER) - (x->kind == DEVICE_CHARGER);
    if (!first) first = (y->kind == DEVICE_DISPLAY) - (x->kind == DEVICE_DISPLAY);
    if (first) return first;
    if (x->location != y->location) return x->location < y->location ? -1 : 1;
    return x->id < y->id ? -1 : x->id > y->id;
}

void ports_sample(void) {
    find_ports();
    uint8_t winner[32];
    int charging = smc_bytes(smc_code("AC-W"), winner) ? (int8_t)winner[0] : 0;
    double in[MAX_CONTROLLERS] = {0}, out[MAX_CONTROLLERS] = {0};
    uint32_t found = controller_bytes(in, out);
    set_port_rates(found, in, out, now_s());

    nport_devices = 0;
    memset(moved, 0, sizeof moved);
    for (int i = 0; i < nports; i++) {
        sample_port(i, charging);
        if (ports[i].charging) add_charger(i);
        if (thunderbolt(i)) add_device(i, ports[i].id + 1, DEVICE_THUNDERBOLT);
    }
    add_displays();
    nairpods = airpods_get(airpods, now_s());
    for (int i = 0; i < nairpods; i++) make_printable(airpods[i].model);
    add_usb();
    sample_storage();
    sample_adapters();
    set_device_rates(now_s());
    fill_port_rates();

    // Ports that say nothing themselves are in use when a device says so.
    for (int i = 0; i < nport_devices; i++) if (!wiring[port_devices[i].port].service) ports[port_devices[i].port].connected = true;
    qsort(port_devices, (size_t)nport_devices, sizeof *port_devices, in_order);
}

// ---------------------------------------------------------------- report

const char *device_kind_name(DeviceKind kind) {
    static const char *names[] = {"Device", "Charger", "Display", "Hub", "Storage", "Camera", "Phone or camera", "Printer", "Network adapter",
                                  "Audio", "Keyboard", "Mouse", "Input device", "Video adapter", "Thunderbolt or USB4"};
    return names[kind];
}

static void print_rate(const char *label, double bytes) {
    const char *units[] = {"B", "KB", "MB", "GB"};
    int u = 0;
    for (; bytes >= 1000 && u < 3; u++) bytes /= 1024;
    printf("%s %.*f %s/s", label, u && bytes < 10 ? 1 : 0, bytes, units[u]);
}

static void print_airpods(const AirPods *a) {
    const struct { const char *name; int level; bool up; } part[] = {
        {"left", a->left, a->left_up}, {"right", a->right, a->right_up}, {"case", a->box, a->box_up}, {"battery", a->whole, a->whole_up}};
    printf("\n%s (%s)\n", a->model, a->connected ? a->wired ? "Bluetooth and cable" : "Bluetooth" : "cable");
    bool any = false;
    for (int i = 0; i < 4; i++) {
        if (part[i].level < 0) continue;
        printf("%s%s %d%%%s", any ? ", " : "  ", part[i].name, part[i].level, part[i].up ? " and charging" : "");
        any = true;
    }
    if (!any) printf("  Open the lid near this Mac to see the battery");
    if (a->minutes > 0) printf(", full in about %d:%02d h", a->minutes / 60, a->minutes % 60);
    puts("");
}

void ports_report(void) {
    if (!nports) puts("macOS does not say what the ports of this Mac are doing.");
    for (int i = 0; i < nports; i++) {
        const Port *p = &ports[i];
        printf("%s%s", i ? "\n" : "", p->name);
        const char *about[] = {p->place, p->link};
        if (p->place[0] || p->link[0]) printf(" (%s%s%s)", about[0], p->place[0] && p->link[0] ? ", " : "", about[1]);
        puts(p->connected ? "" : ": empty");
        if (p->wet) puts("  LIQUID DETECTED: unplug everything and let the port dry");
        if (p->waiting) puts("  macOS is asking whether to allow this accessory");
        if (p->charging && p->in_w >= 0) printf("  Power in   %5.1f W   %.2f V × %.2f A", p->in_w, p->in_v, p->in_a);
        if (p->charging && p->in_w >= 0) p->in_max_w > 0 ? printf(", up to %.0f W\n", p->in_max_w) : puts("");
        if (p->connected && p->out_w > 0.01) printf("  Power out  %5.1f W   %.2f V × %.2f A\n", p->out_w, p->out_v, p->out_a);
        if (p->connected && p->in >= 0) print_rate("  Data       in", p->in), print_rate(", out", p->out), puts("");
        for (int j = 0; j < nport_devices; j++) {
            const PortDevice *d = &port_devices[j];
            if (d->port != i) continue;
            printf("  %*s%s", 2 * d->depth, "", d->mobile ? d->name : device_kind_name(d->kind));
            if (d->name[0] && !d->mobile) printf(": %s", d->name);
            if (d->maker[0] && strncmp(d->name, d->maker, strlen(d->maker))) printf(" (%s)", d->maker);
            if (d->battery >= 0) printf(", battery %d%%%s", d->battery, d->charging ? " and charging" : "");
            if (d->minutes > 0) printf(", full in about %d:%02d h", d->minutes / 60, d->minutes % 60);
            if (d->airpods >= 0) printf(", charging case");
            if (d->locked) printf(", unlock it and tap Trust to see its battery");
            if (d->link >= 1e9) printf(", %.1f Gbps", d->link / 1e9);
            else if (d->link > 0) printf(", %.*f Mbps", d->link < 1e7 && d->link != 1e6 * (int)(d->link / 1e6) ? 1 : 0, d->link / 1e6);
            if (d->in >= 0) print_rate(", in", d->in), print_rate(", out", d->out);
            puts("");
        }
    }
    for (int i = 0; i < nairpods; i++) if (airpods[i].connected || airpods[i].wired) print_airpods(&airpods[i]);
}
