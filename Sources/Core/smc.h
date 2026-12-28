// Read-only access to AppleSMC, which holds temperatures, voltages and currents.
#ifndef SMC_H
#define SMC_H

#include <stdbool.h>
#include <stdint.h>

typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } SmcVersion;
typedef struct { uint16_t version, length; uint32_t cpu, gpu, mem; } SmcLimits;
typedef struct { uint32_t size, type; uint8_t attributes; } SmcKeyInfo;
typedef struct {
    uint32_t key;
    SmcVersion version;
    SmcLimits limits;
    SmcKeyInfo info;
    uint8_t result, status, command;
    uint32_t data32;
    uint8_t bytes[32];
} SmcMessage;

enum { SMC_READ = 5, SMC_KEY_AT_INDEX = 8, SMC_KEY_INFO = 9 };

void smc_open(void);
bool smc_call(SmcMessage *in, SmcMessage *out);
uint32_t smc_code(const char *k);
bool smc_float(uint32_t key, double *value);
int smc_bytes(uint32_t key, uint8_t out[32]);  // returns how many, or 0 if there is no such key

#endif
