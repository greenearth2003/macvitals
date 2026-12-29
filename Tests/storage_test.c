// Tests how the log of the SSD is read and its space is divided. Needs no SSD, so it also runs on a virtual machine.
#include "../Sources/Core/storage.c"  // for its static functions

#include <math.h>
#include <stdio.h>

static int failures;

static void check(bool ok, const char *what) {
    printf("%s  %s\n", ok ? "ok  " : "FAIL", what);
    failures += !ok;
}

static bool near(double a, double b) { return fabs(a - b) < 1e-6 * fmax(1, fabs(b)); }

static void the_log_is_understood(void) {
    uint8_t log[LOG_SIZE] = {0};
    Storage s = {.life = NONE, .spare = NONE, .written = NONE, .read = NONE};
    understand(log, &s);
    check(s.life == NONE && s.written == NONE, "an empty log says nothing");
    log[LOG_SPARE] = 100, log[LOG_USED] = 3;
    log[LOG_READ] = 2, log[LOG_WRITTEN + 1] = 1;  // little endian: 2 and 256
    understand(log, &s);
    check(near(s.life, 0.97) && near(s.spare, 1), "3% used leaves 97%");
    check(near(s.read, 1024000) && near(s.written, 256 * 512000.0), "amounts count in units of 512,000 bytes");
    log[LOG_USED] = 130;
    understand(log, &s);
    check(s.life == 0, "a drive past its rated life has none left");
    log[LOG_SPARE] = 255, log[LOG_USED] = 0;
    understand(log, &s);
    check(s.life == 0, "a log that makes no sense changes nothing");
}

static void space_is_divided(void) {
    split(200, 150, 10);
    check(near(storage.files, 150) && near(storage.swap, 10) && near(storage.system, 40), "macOS is what the rest leaves over");
    split(100, 150, 10);
    check(near(storage.files, 100) && storage.swap == 0 && storage.system == 0, "the parts never add up to more than the whole");
}

static void sampling_is_safe_here(void) {
    io_service_t list[4];
    int n = storage_drivers(list, 4);
    check(n >= 0 && n <= 4 && storage_drivers(list, 0) == 0, "drives are counted within the limit");
    storage_sample(500e9, 300e9);
    check(near(storage.files + storage.system + storage.swap, 200e9), "the parts add up to the space in use");
    check(storage.life <= 1 && storage.spare <= 1, "shares stay within the whole");
}

int main(void) {
    the_log_is_understood();
    space_is_divided();
    sampling_is_safe_here();
    printf("%d failed\n", failures);
    return failures != 0;
}
