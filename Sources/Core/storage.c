#include "storage.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <stdbool.h>
#include <stdint.h>
#include <sys/attr.h>
#include <unistd.h>

#include "vitals.h"

Storage storage = {.life = NONE, .spare = NONE, .written = NONE, .read = NONE};

// What every NVMe drive counts about itself (the "SMART / Health Information" log of the NVMe standard).
// macOS has a library to read it that needs no special rights, but no header for it.
#define SMART_LIBRARY "AA0FA6F9-C2D6-457F-B10B-59A13253292F"
#define SMART_INTERFACE "CCD1DB19-FD9A-4DAF-BF95-12454B230AB6"
enum { LOG_SIZE = 512, LOG_SPARE = 3, LOG_USED = 5, LOG_READ = 32, LOG_WRITTEN = 48 };

typedef struct {
    IUNKNOWN_C_GUTS;
    UInt16 version, revision;
    IOReturn (*read_log)(void *self, void *log);
} SmartInterface;

static double big_number(const uint8_t *bytes) {
    double v = 0;
    for (int i = 15; i >= 0; i--) v = v * 256 + bytes[i];
    return v;
}

static void understand(const uint8_t log[LOG_SIZE], Storage *s) {
    const double unit = 512000;  // the standard counts in thousands of 512 bytes
    double read = big_number(log + LOG_READ) * unit, written = big_number(log + LOG_WRITTEN) * unit;
    if (log[LOG_SPARE] > 100 || written <= 0) return;  // no drive with macOS on it was never written to
    s->life = log[LOG_USED] >= 100 ? 0 : 1 - log[LOG_USED] / 100.0;  // it goes on counting past its rated life
    s->spare = log[LOG_SPARE] / 100.0;
    s->read = read, s->written = written;
}

static bool is_internal(io_registry_entry_t e) {
    CFDictionaryRef d = IORegistryEntrySearchCFProperty(e, kIOServicePlane, CFSTR("Protocol Characteristics"), NULL, kIORegistryIterateRecursively | kIORegistryIterateParents);
    CFStringRef place = d && CFGetTypeID(d) == CFDictionaryGetTypeID() ? CFDictionaryGetValue(d, CFSTR("Physical Interconnect Location")) : NULL;
    bool ok = place && CFEqual(place, CFSTR("Internal"));
    if (d) CFRelease(d);
    return ok;
}

// The drive itself, one step above its driver. A card in the slot of a MacBook Pro is internal as well, but has no such log.
static bool has_log(io_registry_entry_t drive) {
    CFTypeRef v = IORegistryEntryCreateCFProperty(drive, CFSTR("NVMe SMART Capable"), NULL, 0);
    bool ok = v && CFGetTypeID(v) == CFBooleanGetTypeID() && CFBooleanGetValue(v);
    if (v) CFRelease(v);
    return ok;
}

int storage_drivers(io_service_t list[], int max) {
    static io_service_t found[4];
    static int n = -1;
    if (n < 0) {  // the drive cannot be taken out, so once is enough
        io_iterator_t it;
        n = 0;
        if (!IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &it)) {
            for (io_service_t e; (e = IOIteratorNext(it));) {
                io_registry_entry_t drive = 0;
                if (n < 4 && is_internal(e) && !IORegistryEntryGetParentEntry(e, kIOServicePlane, &drive) && has_log(drive)) found[n++] = e;
                else IOObjectRelease(e);
                if (drive) IOObjectRelease(drive);
            }
            IOObjectRelease(it);
        }
    }
    int count = n < max ? n : max;
    for (int i = 0; i < count; i++) list[i] = found[i];
    return count;
}

static bool read_log(io_service_t drive) {
    bool ok = false;
    IOCFPlugInInterface **library = NULL;
    SmartInterface **smart = NULL;
    SInt32 score;
    CFUUIDRef type = CFUUIDCreateFromString(NULL, CFSTR(SMART_LIBRARY)), wanted = CFUUIDCreateFromString(NULL, CFSTR(SMART_INTERFACE));
    if (!IOCreatePlugInInterfaceForService(drive, type, kIOCFPlugInInterfaceID, &library, &score) && library) {
        if (!(*library)->QueryInterface(library, CFUUIDGetUUIDBytes(wanted), (void **)&smart) && smart) {
            uint8_t log[LOG_SIZE] = {0};
            ok = !(*smart)->read_log(smart, log);
            if (ok) understand(log, &storage);
            (*smart)->Release(smart);
        }
        IODestroyPlugInInterface(library);
    }
    CFRelease(type);
    CFRelease(wanted);
    return ok;
}

static double used_by(const char *volume) {
    struct attrlist want = {.bitmapcount = ATTR_BIT_MAP_COUNT, .volattr = ATTR_VOL_INFO | ATTR_VOL_SPACEUSED};
    struct { uint32_t size; off_t used; } __attribute__((packed)) got = {0};
    return getattrlist(volume, &want, &got, sizeof got, 0) ? 0 : (double)got.used;
}

// All volumes share the space of the drive. Some are not mounted, so macOS is what the others leave over.
static void split(double used, double files, double swap) {
    storage.files = files < used ? files : used;
    storage.swap = swap < used - storage.files ? swap : used - storage.files;
    storage.system = used - storage.files - storage.swap;
}

void storage_sample(double total, double free) {
    static double asked;
    enum { LOG_EVERY = 60, AGAIN = 3 };
    split(total > free ? total - free : 0, used_by("/System/Volumes/Data"), used_by("/System/Volumes/VM"));
    double now = now_s();
    if (asked && now - asked < LOG_EVERY) return;
    asked = now;
    io_service_t driver;
    io_registry_entry_t drive;
    if (storage_drivers(&driver, 1) && !IORegistryEntryGetParentEntry(driver, kIOServicePlane, &drive)) {
        // One program at a time may ask, so another one can be in the way for a moment.
        if (!read_log(drive)) asked = now - LOG_EVERY + AGAIN;
        IOObjectRelease(drive);
    }
}
