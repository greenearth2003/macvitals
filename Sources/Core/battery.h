// Battery wear: today's capacity, what it was lost to, and where it is heading.
// Not thread-safe: call everything from one thread or one serial queue.
#ifndef BATTERY_H
#define BATTERY_H

#include <stdbool.h>
#include <time.h>

enum { WEAR_BEST, WEAR_LIKELY, WEAR_WORST };
enum { AGE_TOLD, AGE_COUNTED, AGE_GUESSED };    // by the user; by the battery itself; from when this Mac was set up

typedef struct {
    bool present;                  // there is a battery and its capacity could be read
    bool young;                    // too young to extrapolate from
    bool reliable;                 // enough age and wear to extrapolate from
    int design, raw, nominal;      // mAh
    double health[3];              // starting point of each scenario, 0..1
    double health_macos;           // what System Settings shows, or NONE
    int cycles, rated_cycles;
    double temp_now, temp_avg;     // °C
    int temp_samples;
    time_t since;                  // when it entered service
    double age;                    // years since then
    int age_from;                  // AGE_...
    double trend;                  // measured loss from our own log, fraction per year, or NONE
    double log_days;
} BatteryWear;

BatteryWear wear_read(void);
void wear_set_scenarios(BatteryWear *w);    // fills `health` from the three capacity figures
double wear_health(const BatteryWear *w, int scenario);
double wear_from_cycles(const BatteryWear *w, int scenario);    // part of today's loss
double wear_project(const BatteryWear *w, int scenario, double years, double temp);
double wear_years_to(const BatteryWear *w, int scenario, double health, double temp);  // capped at 10
double wear_temp_factor(double temp, double reference, double activation_energy);
bool wear_set_since(int year, int month, int day);  // when this battery entered service
bool wear_log(void);               // append to the history file; true if the last entry was 30 minutes old
void wear_report(void);


#endif
