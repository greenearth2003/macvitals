// Tests of the battery wear model. Needs no battery and no sensors, so it also runs on a virtual machine.
#include "../Sources/Core/battery.c"  // for its static functions

static int failures;

static void check(bool ok, const char *what) {
    printf("%s  %s\n", ok ? "ok  " : "FAIL", what);
    failures += !ok;
}

static bool near(double a, double b, double tolerance) { return fabs(a - b) <= tolerance; }

static BatteryWear battery(int nominal, int raw, double macos, int cycles, double age) {
    BatteryWear w = {.present = true, .design = 1000, .nominal = nominal, .raw = raw, .health_macos = macos,
                     .cycles = cycles, .rated_cycles = 1000, .age = age, .temp_avg = 32};
    wear_set_scenarios(&w);
    return w;
}

static void scenarios_stay_in_order(void) {
    const struct { const char *name; BatteryWear w; } cases[] = {
        {"heavy use, 1000 cycles", battery(900, 899, .91, 1000, 3)},
        {"little loss after 300 cycles", battery(950, 950, .95, 300, 2)},
        {"new, above its design capacity", battery(1028, 1015, 1, 3, .1)},
        {"macOS shows the lowest figure", battery(880, 900, .85, 200, 2)},
        {"already below 80%", battery(778, 760, .79, 700, 4)},
        {"few cycles, much ageing", battery(881, 854, .92, 45, 1.7)},
        {"macOS shows no figure", battery(900, 880, NONE, 200, 2)},
    };
    for (size_t i = 0; i < sizeof cases / sizeof *cases; i++) {
        const BatteryWear *w = &cases[i].w;
        bool ordered = true, falling = true;
        for (double y = 0; y <= 10; y += .5) {
            double best = wear_project(w, WEAR_BEST, y, -1), likely = wear_project(w, WEAR_LIKELY, y, -1), worst = wear_project(w, WEAR_WORST, y, -1);
            ordered &= best >= likely - 1e-9 && likely >= worst - 1e-9 && best <= 1 && worst >= 0;
            falling &= wear_project(w, WEAR_LIKELY, y + .5, -1) <= likely + 1e-9;
        }
        check(ordered, cases[i].name);
        check(falling, "  and capacity never grows");
    }
}

static void projection(void) {
    BatteryWear w = battery(880, 860, .92, 100, 2);
    for (int s = 0; s < 3; s++) check(near(wear_project(&w, s, 0, -1), w.health[s], 1e-9), "starts at today's capacity");
    check(near(wear_from_cycles(&w, WEAR_LIKELY), .02, 1e-9), "100 of 1000 cycles cost 2%");
    double years = wear_years_to(&w, WEAR_LIKELY, .8, -1);
    check(near(wear_project(&w, WEAR_LIKELY, years, -1), .8, 1e-3), "years to 80% agrees with the projection");
    check(wear_years_to(&w, WEAR_LIKELY, .95, -1) == 0, "a level already passed takes no time");
    check(wear_project(&w, WEAR_LIKELY, 1, 25) > wear_project(&w, WEAR_LIKELY, 1, 40), "a cooler battery lasts longer");
    check(near(wear_project(&w, WEAR_LIKELY, 1, 32), wear_project(&w, WEAR_LIKELY, 1, -1), 1e-9), "its own average changes nothing");
    check(near(wear_temp_factor(30, 30, EA_MID), 1, 1e-12), "no change at the reference temperature");
    check(near(wear_temp_factor(35, 25, EA_MID), 2.05, .05), "10 degrees more about double the wear at 55 kJ/mol");
}

static void write_file(const char *name, const char *text) {
    char path[1024];
    FILE *f = fopen(data_path(name, path), "w");
    if (f) fputs(text, f), fclose(f);
}

static void service_date(void) {
    int from;
    check(!wear_set_since(2019, 1, 1), "refuses a date before Apple silicon");
    check(!wear_set_since(2024, 13, 1), "refuses month 13");
    check(!wear_set_since(2099, 1, 1), "refuses the future");

    // A Mac that was set up again last week, with a battery that has run for 400 days.
    double hours = 400 * 24;
    check(near((time(NULL) - wear_since(hours, 102, &from)) / 86400.0, 400, .1) && from == AGE_COUNTED, "believes what the battery counted");
    time_t setup = wear_since(NONE, 102, &from);
    check(from == AGE_GUESSED && setup <= time(NULL), "falls back to when the Mac was set up");
    check(wear_since(hours * 60, 102, &from) == setup && from == AGE_GUESSED, "ignores a count that is older than Apple silicon");
    check(wear_since(hours / 24, 102, &from) == setup && from == AGE_GUESSED, "ignores a count too short for its cycles");
    check(wear_since(20, 3, &from) != setup && from == AGE_COUNTED, "a battery may be new");

    check(wear_set_since(2024, 9, 17), "accepts a full date");
    time_t t = wear_since(hours, 102, &from);
    struct tm d = *localtime(&t);
    check(from == AGE_TOLD && d.tm_year == 124 && d.tm_mon == 8 && d.tm_mday == 17, "a date from the user comes first");
    write_file("since", "2023-05\n");
    t = wear_since(hours, 102, &from);
    d = *localtime(&t);
    check(from == AGE_TOLD && d.tm_year == 123 && d.tm_mon == 4 && d.tm_mday == 1, "reads the older format without a day");
}

static void history(void) {
    // One reading a day for 100 days, losing 10% of the design capacity per year.
    char text[16384] = "unix_time,battery_c,charge_pct,raw_mah,nominal_mah,macos_health_pct,cycles\n";
    for (int day = 0; day < 100; day++) {
        char line[128];
        snprintf(line, sizeof line, "%d,30.0,80,900,%.3f,90,%d\n", 1700000000 + day * 86400, 950 - 100 * day / 365.25, 100 + day / 5);
        strlcat(text, line, sizeof text);
    }
    write_file("battery.csv", text);
    BatteryWear w = battery(900, 900, .9, 120, 2);
    read_log(&w);
    check(w.temp_samples == 100 && near(w.temp_avg, 30, 1e-9), "averages the logged temperature");
    check(near(w.trend, .10, .002), "finds the measured trend");

    strlcat(text, "1709000000,20.0,80,1000,1000,100,1\n", sizeof text);
    write_file("battery.csv", text);
    w = battery(1000, 1000, 1, 1, .1);
    read_log(&w);
    check(w.temp_samples == 1 && near(w.temp_avg, 20, 1e-9) && w.trend == NONE, "starts over when the battery is replaced");
}

int main(void) {
    char home[] = "/tmp/macvitals-test.XXXXXX", path[1024];
    if (!mkdtemp(home)) return 2;
    setenv("HOME", home, 1);  // never touch the real readings
    snprintf(path, sizeof path, "%s/Library", home), mkdir(path, 0700);
    strlcat(path, "/Application Support", sizeof path), mkdir(path, 0700);

    scenarios_stay_in_order();
    projection();
    service_date();
    history();
    printf("%d failed\n", failures);
    return failures != 0;
}
