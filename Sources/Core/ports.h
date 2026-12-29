// What is plugged into the ports of this Mac, the power going through them, and how fast data moves.
#ifndef PORTS_H
#define PORTS_H

#include "airpods.h"

#include <stdbool.h>
#include <stdint.h>

#define MAX_PORTS 16
#define MAX_DEVICES 48

typedef struct {
    uint64_t id;                 // stays the same until the Mac restarts
    char name[32];               // "USB-C 1", "MagSafe" or "HDMI"
    char type[24];               // as macOS calls it: "USB-C", "MagSafe 3", "HDMI", "USB-A" and so on
    char place[32];              // "left, near screen", "right" or "" if this Mac does not say
    char link[16];               // the fastest it can do: "Thunderbolt", "USB 3", "USB 2" or ""
    int number;                  // as macOS counts
    bool magsafe, connected;
    bool wet;                    // the port has detected liquid
    bool waiting;                // macOS is asking whether to allow the accessory
    bool charging;               // the Mac takes its power from this port
    double out_w, out_v, out_a;  // to the device, or NONE
    double in_w, in_v, in_a;     // from the charger, or NONE
    double in_max_w, in_max_v;   // what the charger agreed to, or NONE
    double in, out;              // bytes per second into and out of the Mac, or NONE
} Port;

typedef enum {
    DEVICE_OTHER, DEVICE_CHARGER, DEVICE_DISPLAY, DEVICE_HUB, DEVICE_STORAGE, DEVICE_CAMERA, DEVICE_PHONE, DEVICE_PRINTER,
    DEVICE_NETWORK, DEVICE_AUDIO, DEVICE_KEYBOARD, DEVICE_MOUSE, DEVICE_INPUT, DEVICE_ADAPTER, DEVICE_THUNDERBOLT
} DeviceKind;

typedef struct {
    uint64_t id;
    int port;                    // index into ports
    DeviceKind kind;
    char name[64], maker[48];    // "" if unknown
    int depth;                   // 1 and up: behind that many hubs
    double link;                 // bits per second, or NONE
    double in, out;              // bytes per second into and out of the Mac, or NONE: only storage and network adapters count them
    int64_t product, serial;     // for displays, to look up the resolution
    uint32_t location;           // for USB devices: the place in the tree of hubs
    bool mobile;                 // an iPhone, iPad or iPod: only these say how full their battery is
    int battery;                 // percent, or -1 if unknown
    bool charging;
    int minutes;                 // until it is full, roughly, or -1
    bool locked;                 // it has to be unlocked and trust this Mac first
    int airpods;                 // index into airpods if this is their case, or -1
} PortDevice;

extern Port ports[MAX_PORTS];
extern PortDevice port_devices[MAX_DEVICES];
extern int nports, nport_devices;
extern AirPods airpods[MAX_AIRPODS];  // over Bluetooth, over a cable or neither
extern int nairpods;

void ports_sample(void);
void ports_report(void);         // prints them
const char *device_kind_name(DeviceKind kind);

typedef struct { int class, subclass, protocol; } UsbInterface;
DeviceKind usb_kind(int device_class, const UsbInterface *list, int n, bool apple_mobile);

#endif
