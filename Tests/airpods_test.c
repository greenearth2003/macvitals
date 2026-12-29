// Tests how the report on Bluetooth devices is read, and how charging is noticed. Needs no AirPods.
#include "../Sources/Core/airpods.c"

static int failures;

static void check(bool ok, const char *what) {
    printf("%s  %s\n", ok ? "ok  " : "FAIL", what);
    failures += !ok;
}

#define DEVICE(name, product, more) "<dict><key>" name "</key><dict><key>device_vendorID</key><string>0x004C</string>" \
    "<key>device_productID</key><string>" product "</string>" more "</dict></dict>"
#define TEXT(key, value) "<key>" key "</key><string>" value "</string>"

static int read_report(const char *connected, const char *away, AirPods out[MAX_AIRPODS]) {
    char xml[8192];
    snprintf(xml, sizeof xml, "<plist version=\"1.0\"><array><dict><key>_items</key><array><dict>"
             "<key>device_connected</key><array>%s</array><key>device_not_connected</key><array>%s</array></dict></array></dict></array></plist>", connected, away);
    CFDataRef data = CFDataCreate(NULL, (const UInt8 *)xml, (CFIndex)strlen(xml));
    CFPropertyListRef report = CFPropertyListCreateWithData(NULL, data, kCFPropertyListImmutable, NULL, NULL);
    int n = report ? parse(report, out) : -1;
    CFRelease(data);
    if (report) CFRelease(report);
    return n;
}

static void reports_are_read(void) {
    AirPods a[MAX_AIRPODS];
    int n = read_report(DEVICE("Mine", "0x200E", TEXT("device_batteryLevelLeft", "98%") TEXT("device_batteryLevelRight", "7%") TEXT("device_serialNumber", "CASE1"))
                        DEVICE("Keyboard", "0x0267", TEXT("device_batteryLevelMain", "50%")) DEVICE("New ones", "0x20FF", ""),
                        DEVICE("Big ones", "0x200A", ""), a);
    check(n == 3, "AirPods are found, and a keyboard is not one of them");
    check(!strcmp(a[0].model, "AirPods Pro") && !strcmp(a[0].serial, "CASE1"), "with their model and the number of the case");
    check(a[0].connected && a[0].left == 98 && a[0].right == 7 && a[0].box == -1 && a[0].whole == -1, "with the battery of each part that says so");
    check(!strcmp(a[1].model, "New ones"), "a model that is not known goes by its own name");
    check(!strcmp(a[2].model, "AirPods Max") && !a[2].connected, "those that are paired but away come after");
    check(read_report("", "", a) == 0, "nothing is paired");
    check(parse(CFSTR("nonsense"), a) == 0, "a report of another shape is ignored");
}

static void charging_is_noticed(void) {
    Climb c = {0};
    int minutes;
    check(!follow(&c, 40, 0, &minutes) && !follow(&c, 40, 20, &minutes), "a level that stays says nothing");
    check(follow(&c, 41, 40, &minutes) && minutes == -1, "one step up means charging, but not how fast");
    follow(&c, 42, 100, &minutes);
    check(follow(&c, 43, 160, &minutes) && minutes == 77, "one percent a minute: 37 minutes to 80%, then 40 more");
    check(follow(&c, 43, 300, &minutes), "a pause between two steps is normal");
    check(!follow(&c, 43, 161 + 600, &minutes) && minutes == -1, "no step for ten minutes means it stopped");
    follow(&c, 44, 800, &minutes);
    check(!follow(&c, 43, 820, &minutes), "a level that falls is not charging");
    check(!follow(&c, -1, 840, &minutes) && !follow(&c, 90, 860, &minutes), "a level that comes back starts afresh");
    follow(&c, 98, 880, &minutes);
    check(!follow(&c, 100, 900, &minutes) && minutes == -1, "full means nothing left to do");
}

static void levels_stay_after_leaving(void) {
    AirPods here = {.model = "AirPods Pro", .name = "Mine", .serial = "CASE1", .connected = true, .left = 50, .right = 51, .box = 80, .whole = -1, .minutes = -1}, away = here;
    away.connected = false, away.left = away.right = away.box = -1;
    update(&here, 1, 1000);
    update(&away, 1, 1100);
    check(known[0].pods.left == 50 && known[0].pods.box == 80 && known[0].pods.seen == 1000 && !known[0].pods.connected, "the last levels stay, with their time");
    strcpy(away.serial, "CASE2");
    update(&away, 1, 1200);
    check(known[0].pods.left == -1 && known[0].pods.seen == 0, "but not for other AirPods with the same name");
    here.left = 52;
    update(&here, 1, 1300);
    here.left = 53;
    update(&here, 1, 1360);
    check(known[0].pods.left_up && !known[0].pods.right_up, "only the bud that rises is charging");
}

int main(void) {
    reports_are_read();
    charging_is_noticed();
    levels_stay_after_leaving();
    printf("%d failed\n", failures);
    return failures != 0;
}
