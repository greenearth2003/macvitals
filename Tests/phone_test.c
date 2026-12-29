// Tests the estimate of how long an iPhone or iPad still has to charge. Needs no device.
#include "../Sources/Core/phone.c"

#include <stdio.h>

static int failures;

static void check(bool ok, const char *what) {
    printf("%s  %s\n", ok ? "ok  " : "FAIL", what);
    failures += !ok;
}

int main(void) {
    int fast = phone_minutes_to_full(0.8, 3600, 3600), weak = phone_minutes_to_full(0.55, 3600, 1150);
    check(fast >= 50 && fast <= 60, "the last fifth takes about an hour on a fast charger");
    check(weak >= 95 && weak <= 115, "a weak charger is slowed down only near the end");
    check(phone_minutes_to_full(0.55, 3600, 2300) < weak, "more current takes less time");
    check(phone_minutes_to_full(0.5, 10000, 500) == 600, "a tiny current stays the same to the end");

    bool falls = true;
    for (int i = 1, last = phone_minutes_to_full(0, 3600, 2000); i <= 100; i++) {
        int now = phone_minutes_to_full(i / 100.0, 3600, 2000);
        falls &= now >= 0 && now <= last, last = now;
    }
    check(falls, "the fuller, the sooner");
    check(phone_minutes_to_full(1, 3600, 100) == 0, "full means no time left");
    check(phone_minutes_to_full(0.5, 3600, -400) == -1, "nothing to say while it is losing charge");
    check(phone_minutes_to_full(0.5, -1, 1000) == -1, "nor without a capacity");

    check(settle(0, 100, 60) == 100 + 3600, "the first estimate counts as it is");
    double after = settle(1000 + 3600, 1000, 120);
    check(after > 4600 && after < 1000 + 7200 && after - 4600 < 1200, "a short dip in the current moves the estimate only a little");
    check(settle(4600, 1000, -1) == 0, "no estimate once it stops charging");
    printf("%d failed\n", failures);
    return failures != 0;
}
