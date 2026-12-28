// Tests how USB devices are recognised. Needs no ports, so it also runs on a virtual machine.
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

int main(void) {
    devices_get_the_right_kind();
    filler_names_are_dropped();
    printf("\n%d failed\n", failures);
    return failures > 0;
}
