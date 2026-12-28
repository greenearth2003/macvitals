#include "smc.h"

#include <IOKit/IOKitLib.h>
#include <string.h>

static io_connect_t smc;

bool smc_call(SmcMessage *in, SmcMessage *out) {
    size_t size = sizeof *out;
    memset(out, 0, sizeof *out);
    return smc && !IOConnectCallStructMethod(smc, 2, in, sizeof *in, out, &size) && !out->result;
}

uint32_t smc_code(const char *k) {
    return (uint32_t)k[0] << 24 | (uint32_t)k[1] << 16 | (uint32_t)k[2] << 8 | (uint32_t)k[3];
}

bool smc_float(uint32_t key, double *value) {
    // Whether a key exists and is a float never changes, so it is asked once.
    static struct { uint32_t key; bool good; } known[128];
    static int nknown;
    int k = 0;
    while (k < nknown && known[k].key != key) k++;
    SmcMessage in = {.key = key, .command = SMC_KEY_INFO}, out;
    if (k == nknown) {
        bool good = smc_call(&in, &out) && out.info.type == smc_code("flt ");
        if (nknown < 128) known[nknown].key = key, known[nknown++].good = good;
        if (!good) return false;
    } else if (!known[k].good) return false;
    in.info.size = sizeof(float);
    in.command = SMC_READ;
    if (!smc_call(&in, &out)) return false;
    float f;
    memcpy(&f, out.bytes, 4);
    *value = f;
    return true;
}

void smc_open(void) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) return;
    if (IOServiceOpen(service, mach_task_self(), 0, &smc)) smc = 0;
    IOObjectRelease(service);
}

int smc_bytes(uint32_t key, uint8_t out[32]) {
    SmcMessage in = {.key = key, .command = SMC_KEY_INFO}, reply;
    if (!smc_call(&in, &reply) || !reply.info.size || reply.info.size > 32) return 0;
    int size = (int)reply.info.size;
    in.info.size = reply.info.size;
    in.command = SMC_READ;
    if (!smc_call(&in, &reply)) return 0;
    memcpy(out, reply.bytes, size);
    return size;
}
