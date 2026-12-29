// Battery wear estimate.
//
// The starting point is the capacity the battery's own gauge reports, not a guess from
// temperature. Today's loss is split into
//   cycle wear      Apple's rating: 20% lost over the rated cycle count
//   calendar wear   everything else, which grows as age^z
// and extrapolated. Published exponents differ (0.5 in Ecker et al. 2012, 0.75 in Schmalstieg
// et al. 2014), and so do the three capacity figures macOS exposes, so there are three scenarios.
//
// Temperature scales calendar wear by the Arrhenius law. Activation energies collected by
// Werner et al. 2021 (doi 10.3390/batteries7020028, table 6) run from about 20 to 86 kJ/mol;
// 55 is used here, near the 58 (Schmalstieg) and 55 (Ecker) reported for full-cell capacity.

#include "battery.h"
#include "vitals.h"

#include <IOKit/IOKitLib.h>
#include <math.h>
#include <pwd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define YEAR (365.25 * 86400)
#define GAS_CONSTANT 8.314462618
#define EA_MID 55e3
#define EA_LOW 35e3
#define EA_HIGH 70e3
#define CYCLE_LOSS 0.2          // at the rated cycle count
#define LOG_EVERY 1800

static const double EXPONENT[3] = {0.5, 0.75, 1.0};

static const char *data_path(const char *file, char out[1024]) {
    // Never a folder that others can write to: they could put a link there in advance.
    const char *home = getenv("HOME");
    const struct passwd *user = home ? NULL : getpwuid(getuid());
    snprintf(out, 1024, "%s/Library/Application Support/macvitals", home ? home : user ? user->pw_dir : "/var/empty");
    mkdir(out, 0700);
    strlcat(out, "/", 1024);
    strlcat(out, file, 1024);
    return out;
}

// ---------------------------------------------------------------- age

bool wear_set_since(int year, int month, int day) {
    time_t now = time(NULL);
    struct tm t = {.tm_year = year - 1900, .tm_mon = month - 1, .tm_mday = day, .tm_isdst = -1};
    if (year < 2020 || month < 1 || month > 12 || day < 1 || day > 31 || mktime(&t) > now) return false;
    char path[1024];
    FILE *f = fopen(data_path("since", path), "w");
    if (!f) return false;
    fprintf(f, "%04d-%02d-%02d\n", year, month, day);
    return fclose(f) == 0;
}

// `hours`: how long the battery says it has been running, or NONE. Its gauge starts
// before the Mac is first set up. Apple does not document this number, so what cannot be true is ignored.
static bool plausible(double hours, int cycles) {
    struct tm first = {.tm_year = 120, .tm_mday = 1, .tm_isdst = -1};  // no Mac with Apple silicon is older
    return hours > 0 && time(NULL) - hours * 3600 >= mktime(&first) && cycles <= 3 * hours / 24 + 3;
}

static time_t wear_since(double hours, int cycles, int *from) {
    char path[1024];
    int year, month, day = 1;
    FILE *f = fopen(data_path("since", path), "r");
    int n = f ? fscanf(f, "%d-%d-%d", &year, &month, &day) : 0;
    if (f) fclose(f);
    if (n >= 2) {
        *from = AGE_TOLD;
        struct tm t = {.tm_year = year - 1900, .tm_mon = month - 1, .tm_mday = day, .tm_isdst = -1};
        return mktime(&t);
    }
    if (plausible(hours, cycles)) {
        *from = AGE_COUNTED;
        return time(NULL) - (time_t)(hours * 3600);
    }
    // Otherwise the oldest trace of this Mac being set up. It may have been set up again long after it was new.
    *from = AGE_GUESSED;
    time_t first = time(NULL);
    const char *traces[] = {"/var/db/.AppleSetupDone", getenv("HOME")};
    for (int i = 0; i < 2; i++) {
        struct stat st;
        if (traces[i] && !stat(traces[i], &st) && st.st_birthtime > 0 && st.st_birthtime < first) first = st.st_birthtime;
    }
    return first;
}

// ---------------------------------------------------------------- readings

static double macos_health(void) {  // slow to query and slow to change, so cached
    static double value = NONE;
    static time_t read_at;
    if (read_at && time(NULL) - read_at < 6 * 3600) return value;
    read_at = time(NULL);
    FILE *f = popen("/usr/sbin/system_profiler SPPowerDataType -json 2>/dev/null", "r");
    char line[512];
    int pct;
    while (f && fgets(line, sizeof line, f)) {
        char *p = strstr(line, "health_maximum_capacity");
        if (p && (p = strchr(p, ':')) && sscanf(p, ": \"%d%%", &pct) == 1) value = pct / 100.0;
    }
    if (f) pclose(f);
    return value;
}

static void read_log(BatteryWear *w) {
    char path[1024], line[256];
    double sum = 0, first = 0, last = 0;
    double n = 0, sx = 0, sy = 0, sxx = 0, sxy = 0, last_cycles = 0;
    FILE *f = fopen(data_path("battery.csv", path), "r");
    while (f && fgets(line, sizeof line, f)) {
        double t, temp, soc, raw, nominal, macos, cycles;
        if (sscanf(line, "%lf,%lf,%lf,%lf,%lf,%lf,%lf", &t, &temp, &soc, &raw, &nominal, &macos, &cycles) != 7) continue;
        if (cycles < last_cycles) sum = first = n = sx = sy = sxx = sxy = 0, w->temp_samples = 0;  // a new battery
        last_cycles = cycles;
        if (temp > 0) sum += temp, w->temp_samples++;
        if (!first) first = t;
        last = t;
        double x = (t - first) / YEAR, y = nominal / w->design;
        n++, sx += x, sy += y, sxx += x * x, sxy += x * y;
    }
    if (f) fclose(f);
    w->temp_avg = w->temp_samples ? sum / w->temp_samples : w->temp_now;
    w->log_days = (last - first) / 86400;
    double var = n * sxx - sx * sx;
    // The gauge drifts by a few percent between calibrations; a shorter slope is noise.
    w->trend = w->log_days >= 60 && var > 0 ? -(n * sxy - sx * sy) / var : NONE;
}

static bool hours_of(io_registry_entry_t e, double *hours) {
    int64_t v;
    CFDictionaryRef data = IORegistryEntryCreateCFProperty(e, CFSTR("BatteryData"), NULL, 0);
    bool dict = data && CFGetTypeID(data) == CFDictionaryGetTypeID();
    bool found = dict && dict_num(CFDictionaryGetValue(data, CFSTR("LifetimeData")), CFSTR("TotalOperatingTime"), &v);
    if (found) *hours = (double)v;
    if (data) CFRelease(data);
    return found;
}

// How long the battery has been running. macOS 27 keeps this with the pack, an entry below the battery.
static double hours_counted(io_registry_entry_t battery) {
    double hours = NONE;
    io_iterator_t below;
    if (hours_of(battery, &hours) || IORegistryEntryCreateIterator(battery, kIOServicePlane, kIORegistryIterateRecursively, &below)) return hours;
    bool found = false;
    for (io_registry_entry_t e; (e = IOIteratorNext(below)); IOObjectRelease(e)) found = found || hours_of(e, &hours);
    IOObjectRelease(below);
    return hours;
}

BatteryWear wear_read(void) {
    BatteryWear w = {.temp_now = NONE, .temp_avg = NONE, .health_macos = NONE, .trend = NONE, .rated_cycles = 1000};
    io_service_t e = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"));
    if (!e) return w;
    CFMutableDictionaryRef d = NULL;
    if (!IORegistryEntryCreateCFProperties(e, &d, NULL, 0) && d) {
        CFDictionaryRef data = CFDictionaryGetValue(d, CFSTR("BatteryData"));
        int64_t v;
        // Older systems publish the capacities at the top level instead of in BatteryData.
        if (dict_num(data, CFSTR("DesignCapacity"), &v) || dict_num(d, CFSTR("DesignCapacity"), &v)) w.design = (int)v;
        if (dict_num(data, CFSTR("AppleRawMaxCapacity"), &v) || dict_num(d, CFSTR("AppleRawMaxCapacity"), &v)) w.raw = (int)v;
        if (dict_num(data, CFSTR("NominalChargeCapacity"), &v) || dict_num(d, CFSTR("NominalChargeCapacity"), &v)) w.nominal = (int)v;
        if (dict_num(d, CFSTR("CycleCount"), &v)) w.cycles = (int)v;
        if (dict_num(d, CFSTR("DesignCycleCount9C"), &v) && v > 0) w.rated_cycles = (int)v;
        CFRelease(d);
    }
    double hours = hours_counted(e);
    IOObjectRelease(e);
    if (w.design <= 0 || (w.raw <= 0 && w.nominal <= 0)) return w;
    if (w.nominal <= 0) w.nominal = w.raw;
    if (w.raw <= 0) w.raw = w.nominal;
    w.present = true;

    w.health_macos = macos_health();
    wear_set_scenarios(&w);
    w.temp_now = sensors[T_BATT].now;
    w.since = wear_since(hours, w.cycles, &w.age_from);
    w.age = (time(NULL) - w.since) / YEAR;
    w.young = w.age < 0.5;
    w.reliable = !w.young && w.nominal <= 0.98 * w.design;
    read_log(&w);
    return w;
}

bool wear_log(void) {
    static time_t next;    // no need to look at the file before this
    char path[1024];
    struct stat st;
    if (time(NULL) < next) return false;
    if (!stat(data_path("battery.csv", path), &st) && time(NULL) - st.st_mtime < LOG_EVERY) {
        next = st.st_mtime + LOG_EVERY;
        return false;
    }
    next = time(NULL) + LOG_EVERY;
    vitals_sample(S_TEMPS | S_BATTERY);
    BatteryWear w = wear_read();
    if (!w.present) return true;
    FILE *f = fopen(path, "a");
    if (!f) return true;
    if (ftell(f) == 0) fputs("unix_time,battery_c,charge_pct,raw_mah,nominal_mah,macos_health_pct,cycles\n", f);
    fprintf(f, "%ld,%.1f,%d,%d,%d,%.0f,%d\n", (long)time(NULL), w.temp_now, vitals.batt_pct, w.raw, w.nominal,
            w.health_macos * 100, w.cycles);
    fclose(f);
    return true;
}

// ---------------------------------------------------------------- model

void wear_set_scenarios(BatteryWear *w) {
    double raw = (double)w->raw / w->design, nominal = (double)w->nominal / w->design;
    double low = w->health_macos > 0 ? fmin(raw, w->health_macos) : raw;
    w->health[WEAR_LIKELY] = fmin(1, nominal);  // a new battery can hold more than its design capacity
    w->health[WEAR_BEST] = fmin(1, fmax(w->health_macos, fmax(raw, nominal)));
    w->health[WEAR_WORST] = fmin(w->health[WEAR_LIKELY], low);
}

double wear_temp_factor(double temp, double reference, double activation_energy) {
    return exp(activation_energy / GAS_CONSTANT * (1 / (reference + 273.15) - 1 / (temp + 273.15)));
}

double wear_health(const BatteryWear *w, int scenario) { return w->health[scenario]; }

double wear_from_cycles(const BatteryWear *w, int scenario) {
    return fmin(CYCLE_LOSS * w->cycles / w->rated_cycles, 1 - w->health[scenario]);
}

// Capacity `years` from now if use continues as before. temp < 0 keeps today's average temperature.
double wear_project(const BatteryWear *w, int scenario, double years, double temp) {
    double age = fmax(w->age, 1 / 12.0), cycle = wear_from_cycles(w, scenario);
    double calendar = 1 - w->health[scenario] - cycle;
    double added = calendar * (pow((age + years) / age, EXPONENT[scenario]) - 1);
    if (temp >= 0 && w->temp_avg > 0) added *= wear_temp_factor(temp, w->temp_avg, EA_MID);
    // Rated cycle wear can exceed everything this battery has lost so far. Only the worst case expects
    // the future to be harder than the past.
    double rate = scenario == WEAR_WORST ? CYCLE_LOSS * w->cycles / w->rated_cycles : wear_from_cycles(w, WEAR_LIKELY);
    double cycles_added = rate * years / age;
    return fmax(0, w->health[scenario] - added - cycles_added);
}

double wear_years_to(const BatteryWear *w, int scenario, double health, double temp) {
    double lo = 0, hi = 10;
    if (w->health[scenario] <= health) return 0;
    if (wear_project(w, scenario, hi, temp) > health) return hi;
    for (int i = 0; i < 40; i++) {
        double mid = (lo + hi) / 2;
        if (wear_project(w, scenario, mid, temp) > health) lo = mid;
        else hi = mid;
    }
    return hi;
}

// ---------------------------------------------------------------- report

static void print_years(double y) {
    if (y <= 0) printf("%12s", "already");
    else if (y >= 10) printf("%12s", "over 10 yr");
    else printf("%9.1f yr", y);
}

void wear_report(void) {
    BatteryWear w = wear_read();
    if (!w.present) {
        puts("No battery, or its capacity cannot be read.");
        return;
    }
    static const int order[] = {WEAR_BEST, WEAR_LIKELY, WEAR_WORST};
    static const char *source[] = {"", " (counted by the battery itself)", " (guessed; correct it with --since YYYY-MM)"};
    char since[16], age[24];
    strftime(since, sizeof since, "%Y-%m", localtime(&w.since));
    if (w.age >= 1) snprintf(age, sizeof age, "%.1f years", w.age);
    else snprintf(age, sizeof age, "%d months", (int)(w.age * 12));

    puts("Battery now");
    printf("  Design capacity      %5d mAh\n", w.design);
    printf("  Nominal capacity     %5d mAh   %.1f%%\n", w.nominal, 100.0 * w.nominal / w.design);
    printf("  Raw full charge      %5d mAh   %.1f%%\n", w.raw, 100.0 * w.raw / w.design);
    if (w.health_macos > 0) printf("  macOS reports                    %.0f%%\n", w.health_macos * 100);
    printf("  Cycles               %5d of %d rated\n", w.cycles, w.rated_cycles);
    if (w.temp_now > 0) printf("  Temperature          %5.1f °C now, %.1f °C average of %d reading%s\n", w.temp_now, w.temp_avg, w.temp_samples, w.temp_samples == 1 ? "" : "s");
    printf("  In use since         %s     %s%s\n", since, age, source[w.age_from]);

    if (!w.reliable) {
        puts(w.young ? "\nToo new to extrapolate from. Check again when it is older than six months." : "\nIt has lost almost nothing so far, so there is nothing to extrapolate from.");
        return;
    }
    double cycle = wear_from_cycles(&w, WEAR_LIKELY);
    printf("\nWear so far: %.1f%% (cycles about %.1f%%, age and heat about %.1f%%)\n", 100 * (1 - w.health[WEAR_LIKELY]), 100 * cycle,
           100 * (1 - w.health[WEAR_LIKELY] - cycle));

    printf("\nEstimate                 best      likely       worst\n");
    printf("  Loss in 1 year ");
    for (int i = 0; i < 3; i++) printf("%11.1f%%", 100 * (w.health[order[i]] - wear_project(&w, order[i], 1, -1)));
    for (int y = 1; y <= 3; y++) {
        printf("\n  Capacity in %d yr", y);
        for (int i = 0; i < 3; i++) printf("%11.0f%%", 100 * wear_project(&w, order[i], y, -1));
    }
    printf("\n  Down to 80%%    ");
    for (int i = 0; i < 3; i++) print_years(wear_years_to(&w, order[i], 0.8, -1));

    if (w.temp_avg > 0) {
        printf("\n\nEffect of battery temperature on wear from age (now %.1f °C = 1x)\n", w.temp_avg);
        for (int t = 20; t <= 45; t += 5) {
            double a = wear_temp_factor(t, w.temp_avg, EA_LOW), b = wear_temp_factor(t, w.temp_avg, EA_HIGH);
            printf("  %d °C   %.1fx  (%.1f to %.1f)   likely loss in 1 year %.1f%%\n", t, wear_temp_factor(t, w.temp_avg, EA_MID), fmin(a, b),
                   fmax(a, b), 100 * (w.health[WEAR_LIKELY] - wear_project(&w, WEAR_LIKELY, 1, t)));
        }
    }
    if (w.trend > 0) printf("\nMeasured over %.0f days of readings: %.1f%% lost per year\n", w.log_days, w.trend * 100);
    else if (w.trend != NONE) printf("\nMeasured over %.0f days of readings: no measurable loss\n", w.log_days);
    else printf("\nMeasured trend: needs 60 days of readings, have %.0f. One is saved every 30 minutes while macvitals runs.\n", w.log_days);
    puts("This is a model, not a measurement: capacity readings move by a few percent on their own.");
}
