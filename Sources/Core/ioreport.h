// The parts of libIOReport used here. It is a private library, so it is linked weakly: test a function before calling it.
#ifndef IOREPORT_H
#define IOREPORT_H

#include <CoreFoundation/CoreFoundation.h>

typedef struct IOReportSubscription *IOReportSub;
#define WEAK __attribute__((weak_import))
extern CFDictionaryRef IOReportCopyChannelsInGroup(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t) WEAK;
extern void IOReportMergeChannels(CFDictionaryRef, CFDictionaryRef, CFTypeRef) WEAK;
extern IOReportSub IOReportCreateSubscription(void *, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t, CFTypeRef) WEAK;
extern CFDictionaryRef IOReportCreateSamples(IOReportSub, CFMutableDictionaryRef, CFTypeRef) WEAK;
extern CFDictionaryRef IOReportCreateSamplesDelta(CFDictionaryRef, CFDictionaryRef, CFTypeRef) WEAK;
extern CFStringRef IOReportChannelGetChannelName(CFDictionaryRef) WEAK;
extern CFStringRef IOReportChannelGetGroup(CFDictionaryRef) WEAK;
extern CFStringRef IOReportChannelGetUnitLabel(CFDictionaryRef) WEAK;
extern int64_t IOReportSimpleGetIntegerValue(CFDictionaryRef, int32_t) WEAK;
extern int32_t IOReportStateGetCount(CFDictionaryRef) WEAK;
extern CFStringRef IOReportStateGetNameForIndex(CFDictionaryRef, int32_t) WEAK;
extern int64_t IOReportStateGetResidency(CFDictionaryRef, int32_t) WEAK;

#endif
