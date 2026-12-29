// Tests how USB devices are recognised and ports are named. Needs no ports, so it also runs on a virtual machine.
#include "../Sources/Core/ports.c"  // for its static functions

static int failures;

static void check(bool ok, const char *what) {
    printf("%s  %s\n", ok ? "ok  " : "FAIL", what);
    failures += !ok;
}

static void devices_get_the_right_kind(void) {
    const struct { const char *what; int class; UsbInterface list[4]; int n; bool mobile; DeviceKind kind; } cases[] = {
        {"hub", 9, {{9, 0, 0}}, 1, false, DEVICE_HUB},
        {"USB stick", 0, {{8, 6, 80}}, 1, false, DEVICE_STORAGE},
        {"fast SSD (UASP)", 0, {{8, 6, 80}, {8, 6, 98}}, 2, false, DEVICE_STORAGE},
        {"iPhone", 0, {{6, 1, 1}, {255, 254, 2}}, 2, true, DEVICE_PHONE},
        {"Android phone", 0, {{6, 1, 1}, {255, 66, 1}}, 2, false, DEVICE_PHONE},
        {"webcam with a microphone", 239, {{14, 1, 0}, {14, 2, 0}, {1, 1, 0}, {1, 2, 0}}, 4, false, DEVICE_CAMERA},
        {"headset with buttons", 0, {{1, 1, 0}, {1, 2, 0}, {3, 0, 0}}, 3, false, DEVICE_AUDIO},
        {"keyboard", 0, {{3, 1, 1}, {3, 0, 0}}, 2, false, DEVICE_KEYBOARD},
        {"mouse", 0, {{3, 1, 2}}, 1, false, DEVICE_MOUSE},
        {"wireless receiver for both", 0, {{3, 1, 1}, {3, 1, 2}}, 2, false, DEVICE_KEYBOARD},
        {"game controller", 0, {{3, 0, 0}}, 1, false, DEVICE_INPUT},
        {"printer", 0, {{7, 1, 2}}, 1, false, DEVICE_PRINTER},
        {"network adapter (NCM)", 0, {{2, 13, 0}, {10, 0, 1}}, 2, false, DEVICE_NETWORK},
        {"serial adapter is not a network", 2, {{2, 2, 1}, {10, 0, 0}}, 2, false, DEVICE_OTHER},
        {"video adapter", 17, {{17, 0, 0}}, 1, false, DEVICE_ADAPTER},
        {"nothing known", 0, {{0}}, 0, false, DEVICE_OTHER},
        {"class out of range", 0, {{-1, 0, 0}, {300, 0, 0}}, 2, false, DEVICE_OTHER},
    };
    for (size_t i = 0; i < sizeof cases / sizeof *cases; i++)
        check(usb_kind(cases[i].class, cases[i].list, cases[i].n, cases[i].mobile) == cases[i].kind, cases[i].what);
}

static void filler_names_are_dropped(void) {
    const struct { const char *raw, *clean; } cases[] = {
        {"xxxxxxxx", ""}, {"0000", ""}, {"", ""}, {"   ", ""}, {"  SanDisk ", "SanDisk"}, {"USB 3.0 Hub", "USB 3.0 Hub"}, {"aab", "aab"},
    };
    for (size_t i = 0; i < sizeof cases / sizeof *cases; i++) {
        char s[64], what[96];
        strlcpy(s, cases[i].raw, sizeof s);
        drop_filler(s);
        snprintf(what, sizeof what, "name \"%s\" becomes \"%s\"", cases[i].raw, cases[i].clean);
        check(!strcmp(s, cases[i].clean), what);
    }
}

static void have_ports(const char *list[][3], int n) {
    nports = 0;
    memset(wiring, 0, sizeof wiring);
    for (int i = 0; i < n; i++) {
        Port p = {.number = atoi(list[i][2]), .magsafe = !strncmp(list[i][0], "MagSafe", 7)};
        strlcpy(p.type, list[i][0], sizeof p.type);
        strlcpy(p.place, list[i][1], sizeof p.place);
        int at = nports++;
        for (; at > 0 && rank(&ports[at - 1]) > rank(&p); at--) ports[at] = ports[at - 1];
        ports[at] = p;
    }
    name_ports();
}

static bool named(const char *want) {
    char all[256] = "";
    for (int i = 0; i < nports; i++) strlcat(all, i ? ", " : "", sizeof all), strlcat(all, ports[i].name, sizeof all);
    if (strcmp(all, want)) printf("      got %s\n", all);
    return !strcmp(all, want);
}

static bool placed(int port, const char *want) {
    if (strcmp(ports[port].place, want)) printf("      got %s\n", ports[port].place);
    return !strcmp(ports[port].place, want);
}

static void ports_are_numbered_from_one(void) {
    // Next to the screen ("rear") comes first, whatever number macOS gives it. As seen on a real MacBook Air M4.
    lid = true;
    have_ports((const char *[][3]){{"USB-C", "left-rear", "2"}, {"USB-C", "left-front", "1"}, {"MagSafe 3", "", "1"}}, 3);
    check(named("MagSafe, USB-C 1, USB-C 2") && ports[1].number == 2 && ports[2].number == 1, "MacBook Air: the port next to the screen is USB-C 1");
    place_ports();
    check(placed(0, "left") && placed(1, "left, near screen") && placed(2, "left, far from screen"), "and says so");
    have_ports((const char *[][3]){{"HDMI", "", "1"}, {"USB-C", "right", "3"}, {"USB-C", "left-rear", "2"}, {"MagSafe 3", "", "1"}, {"USB-C", "left-front", "1"}}, 5);
    check(named("MagSafe, USB-C 1, USB-C 2, USB-C 3, HDMI") && ports[1].number == 2 && ports[2].number == 1, "MacBook Pro: three USB-C ports and HDMI");
    place_ports();
    check(placed(1, "left, near screen") && placed(2, "left, far from screen") && placed(3, "right") && placed(4, "right"), "MacBook Pro: where they are");
    place_ports();
    check(placed(1, "left, near screen") && placed(3, "right"), "asking twice changes nothing");
    Port near = {.type = "USB-C", .link = "USB 3", .number = 2}, far = {.type = "USB-C", .link = "USB 2", .number = 1};
    check(rank(&near) < rank(&far), "MacBook Neo: the USB 3 port comes before the USB 2 port");
    have_ports((const char *[][3]){{"USB-C", "", "3"}, {"USB-C", "", "1"}, {"USB-C", "", "2"}}, 3);
    place_ports();
    check(placed(0, "left, near screen") && placed(1, "left, far from screen") && placed(2, "right") && ports[0].number == 1, "MacBook Pro without places from macOS: by number");
    have_ports((const char *[][3]){{"USB-C", "right-front", "1"}, {"USB-C", "left-front", "2"}}, 2);
    check(named("USB-C 1, USB-C 2") && strstr(ports[0].place, "left"), "left comes before right, whatever macOS counts");
    have_ports((const char *[][3]){{"USB-C", "right-rear", "1"}, {"USB-C", "left-front", "2"}, {"USB-C", "left-rear", "3"}}, 3);
    check(ports[0].number == 3 && ports[1].number == 2 && ports[2].number == 1, "and the whole left side before the right one");
    lid = false;
    have_ports((const char *[][3]){{"USB-C", "front-left", "1"}, {"USB-C", "back-right", "3"}, {"USB-C", "back-left", "2"}}, 3);
    place_ports();
    check(placed(0, "back-left") && placed(1, "back-right") && placed(2, "front-left"), "a Mac without a lid: the back first, in the words of macOS");
    have_ports((const char *[][3]){{"USB-A", "", "2"}, {"USB-C", "", "3"}, {"USB-C", "", "1"}, {"USB-A", "", "1"}, {"USB-C", "", "2"}, {"SD Card", "", "1"}, {"HDMI", "", "1"}}, 7);
    check(named("USB-C 1, USB-C 2, USB-C 3, USB-A 1, USB-A 2, HDMI, SD Card"), "no places known: in the order of macOS");
    have_ports((const char *[][3]){{"USB-C", "", "1"}}, 1);
    check(named("USB-C 1"), "a single USB-C port has a number too");

    int port = add_port(601, "HDMI", HDMI, 1);
    check(named("USB-C 1, HDMI") && find_port(HDMI, 1) == port, "an HDMI port that turns up is added once");
    add_port(602, "HDMI", HDMI, 2);
    check(named("USB-C 1, HDMI 1, HDMI 2"), "two HDMI ports get numbers");
    while (add_port(700, "USB-A", -100, 0) >= 0) {}
    check(nports == MAX_PORTS, "no more ports than there is room for");
}

static void put(int port, uint64_t id, DeviceKind kind, uint32_t location) { add_device(port, id, kind)->location = location; }

static void devices_follow_their_hub(void) {
    nport_devices = 0;
    put(1, 1, DEVICE_KEYBOARD, 0x00110000);
    put(0, 9, DEVICE_HUB, 0x00200000);
    put(0, 3, DEVICE_KEYBOARD, 0x00110000);
    put(0, 5, DEVICE_STORAGE, 0x00210000);
    put(0, 8, DEVICE_HUB, 0x00100000);
    put(0, 7, DEVICE_DISPLAY, 0);
    put(0, 6, DEVICE_CHARGER, 0);
    qsort(port_devices, (size_t)nport_devices, sizeof *port_devices, in_order);
    const uint64_t want[] = {6, 7, 8, 3, 9, 5, 1};
    bool ok = true;
    for (int i = 0; i < 7; i++) ok &= port_devices[i].id == want[i];
    check(ok, "charger, display, then each hub with its own devices");
}

static void rates_are_right(void) {
    have_ports((const char *[][3]){{"USB-C", "left-rear", "1"}, {"USB-A", "", "1"}}, 2);
    wiring[0].controller = 0, wiring[1].controller = -1;
    double in[MAX_CONTROLLERS] = {5e9}, out[MAX_CONTROLLERS] = {2e9}, nothing[MAX_CONTROLLERS] = {0};
    set_port_rates(1, in, out, 100);
    check(ports[0].in == 0 && ports[0].out == 0 && ports[1].in == NONE, "the first reading is not a rate");
    set_port_rates(0, nothing, nothing, 102);
    check(ports[0].in == NONE, "a failed reading gives no rate");
    in[0] += 4e6, out[0] += 8e6;
    set_port_rates(1, in, out, 104);
    check(ports[0].in == 1e6 && ports[0].out == 2e6, "and no spike after it");

    double before[2] = {0};
    for (int round = 0; round < 2; round++) {
        nport_devices = 0;
        memset(moved, 0, sizeof moved);
        PortDevice *phone = add_device(1, 77, DEVICE_PHONE);
        add_device(0, 78, DEVICE_KEYBOARD);
        add_bytes(phone, 1000 + before[0], 0), add_bytes(phone, 9e8 + before[1], 0);
        set_device_rates(200 + 2 * round);
        before[0] = 400, before[1] = 600;
    }
    check(port_devices[0].in == 500, "two network interfaces of one phone are added up");
    check(port_devices[1].in == NONE, "a keyboard has no rate");
    fill_port_rates();
    check(ports[1].in == 500 && ports[0].in == 1e6, "a port without counters gets the sum of its devices, the others keep theirs");
    int late = add_port(5, "HDMI", HDMI, 1);
    check(ports[late].out_w == NONE && ports[late].in == NONE, "a new port starts without readings, not with zeros");
}

static void names_cannot_command_the_terminal(void) {
    const struct { const char *raw, *clean; } cases[] = {
        {"\033]0;hello\007Drive", " ]0;hello Drive"}, {"a\nb\rc\td\177", "a b c d "}, {"\302\2332J", "  2J"}, {"Loa Bluetooth của Minh é", "Loa Bluetooth của Minh é"}, {"\302\240x\302", "\302\240x\302"},
    };
    for (size_t i = 0; i < sizeof cases / sizeof *cases; i++) {
        char s[64];
        CFDataRef raw = CFDataCreate(NULL, (const UInt8 *)cases[i].raw, (CFIndex)strlen(cases[i].raw));
        copy_text(raw, s, sizeof s);
        CFRelease(raw);
        check(!strcmp(s, cases[i].clean), "a name without control characters");
    }
}

int main(void) {
    names_cannot_command_the_terminal();
    devices_follow_their_hub();
    rates_are_right();
    ports_are_numbered_from_one();
    devices_get_the_right_kind();
    filler_names_are_dropped();
    printf("\n%d failed\n", failures);
    return failures > 0;
}
