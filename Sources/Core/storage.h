// The drive inside the Mac: what fills it, and how worn it is.
#ifndef STORAGE_H
#define STORAGE_H

#include <IOKit/IOKitLib.h>

typedef struct {
    double files, system, swap;  // bytes: your data and apps, macOS, and memory that was moved to the drive
    double life, spare;          // 0..1: of its rated life, and of its replacement cells. NONE if the drive does not say
    double written, read;        // bytes since it was new, or NONE
} Storage;

extern Storage storage;

void storage_sample(double total, double free);  // bytes of the whole drive

// The drivers of the drives inside the Mac, which count what is read and written. Returns how many there are.
int storage_drivers(io_service_t list[], int max);

#endif
