// The model and battery of an iPhone, iPad or iPod on a cable.
#ifndef PHONE_H
#define PHONE_H

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    char model[64];   // "iPhone XS Max", or "" while unknown
    int battery;      // percent, or -1 while unknown
    bool charging;
    int minutes;      // until it is full, roughly, or -1 while unknown or not charging
    bool locked;      // it keeps its battery to itself until it is unlocked and trusts this Mac
} Phone;

// What is known so far. Asking the device takes a tenth of a second or more, so that happens in the background, once a minute.
// `id` changes when the device is plugged in again, `location` is its place on the USB bus.
Phone phone_get(uint64_t id, uint32_t location, double now);

// An estimate from how full it is (0 to 1), what the battery holds and the current going into it. -1 if that says nothing.
int phone_minutes_to_full(double level, double full_mah, double milliamps);

#endif
