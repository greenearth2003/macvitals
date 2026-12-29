// AirPods and Beats that are paired with this Mac: which model, and how full each part is.
#ifndef AIRPODS_H
#define AIRPODS_H

#include <stdbool.h>

#define MAX_AIRPODS 4

typedef struct {
    char model[48];               // "AirPods Pro", or the name if the model is new
    char name[64], serial[32];    // the serial number is that of the case, which it also gives over a cable
    bool connected;               // over Bluetooth; only then is the battery reported
    bool wired;                   // the case is on a cable to this Mac; set by ports_sample
    int left, right, box, whole;  // percent, or -1. `whole` is for models in one piece
    bool left_up, right_up, box_up, whole_up;  // it is charging
    double seen;                  // when the battery was last reported, or 0
    int minutes;                  // until everything that is charging is full, roughly, or -1
} AirPods;

// Copies what is known so far and returns how many there are. Asks macOS in the background, every 20 seconds.
int airpods_get(AirPods out[MAX_AIRPODS], double now);

#endif
