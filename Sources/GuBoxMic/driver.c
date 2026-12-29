// guBOX Mic: a microphone that other apps can choose. It hears what guBOX Voice plays to a
// second, hidden device, "guBOX Mic Feed". Mono, 48 kHz. Core Audio runs this in a process of
// its own, without access to the user's files.
//
// Both devices share one clock, which never restarts, so a sample time means the same moment on
// either. Without a feed the microphone is silent.
//
// Built and signed by Scripts/bundle-app.sh; installed by guBOXKit's VoiceDriver. Raise
// CFBundleVersion in Info.plist with every change: that is how guBOX offers the new one.
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CoreFoundation.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdatomic.h>
#include <string.h>
#define RATE 48000.0
#define PERIOD 16384
#define RING 65536
enum { kMic = 2, kMicStream = 3, kFeed = 4, kFeedStream = 5 };
#define MIC_UID "guBOX-Mic"
#define FEED_UID "guBOX-Mic-Feed"
static pthread_mutex_t gLock = PTHREAD_MUTEX_INITIALIZER;
static UInt32 gRunning[2]; static UInt64 gAnchor; static Float64 gTicksPerFrame;
static int IsDevice(AudioObjectID o) { return o == kMic || o == kFeed; }
static Float32 gRing[RING]; static _Atomic SInt64 gEnd;
static atomic_uint gRefs = 1;

static HRESULT Query(void*, REFIID, LPVOID*);
static ULONG AddRef(void *d) { return atomic_fetch_add(&gRefs, 1) + 1; }
static ULONG Release(void *d) { return atomic_fetch_sub(&gRefs, 1) - 1; }
static OSStatus Init(AudioServerPlugInDriverRef d, AudioServerPlugInHostRef h) {
    mach_timebase_info_data_t t; mach_timebase_info(&t);
    gTicksPerFrame = 1e9 * t.denom / t.numer / RATE; gAnchor = mach_absolute_time(); return 0;
}
static OSStatus Create(AudioServerPlugInDriverRef d, CFDictionaryRef a, const AudioServerPlugInClientInfo *c, AudioObjectID *o) { return kAudioHardwareUnsupportedOperationError; }
static OSStatus Destroy(AudioServerPlugInDriverRef d, AudioObjectID o) { return kAudioHardwareUnsupportedOperationError; }
static OSStatus Client(AudioServerPlugInDriverRef d, AudioObjectID o, const AudioServerPlugInClientInfo *c) { return IsDevice(o) ? 0 : kAudioHardwareBadObjectError; }
static OSStatus Config(AudioServerPlugInDriverRef d, AudioObjectID o, UInt64 a, void *i) { return 0; }

static AudioStreamBasicDescription Format(void) {
    return (AudioStreamBasicDescription){ RATE, kAudioFormatLinearPCM, kAudioFormatFlagsNativeFloatPacked, 4, 1, 4, 1, 32, 0 };
}
#define U32(v) do { UInt32 x_ = (v); memcpy(b, &x_, 4); *n = 4; return 0; } while (0)
#define NEED(s) if (cap < (s)) return kAudioHardwareBadPropertySizeError
#define STR(v) do { NEED(sizeof(CFStringRef)); *(CFStringRef*)b = CFSTR(v); CFRetain(*(CFStringRef*)b); *n = sizeof(CFStringRef); return 0; } while (0)
#define PUT(v) do { NEED(sizeof(v)); memcpy(b, &(v), sizeof(v)); *n = sizeof(v); return 0; } while (0)
// Lists may be asked for with less room than they need: give what fits.
static OSStatus List(const AudioObjectID *l, UInt32 c, UInt32 cap, UInt32 *n, void *b) {
    UInt32 fit = cap / 4 < c ? cap / 4 : c; memcpy(b, l, fit * 4); *n = fit * 4; return 0;
}
static OSStatus Get(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 cap, UInt32 *n, void *b) {
    const AudioObjectID devices[] = { kMic, kFeed };
    if (o == kAudioObjectPlugInObject) switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass: NEED(4); U32(kAudioObjectClassID);
        case kAudioObjectPropertyClass: NEED(4); U32(kAudioPlugInClassID);
        case kAudioObjectPropertyOwner: NEED(4); U32(kAudioObjectUnknown);
        case kAudioObjectPropertyManufacturer: STR("guBOX");
        case kAudioObjectPropertyOwnedObjects: case kAudioPlugInPropertyDeviceList: return List(devices, 2, cap, n, b);
        case kAudioPlugInPropertyTranslateUIDToDevice: NEED(4);
            if (qs != sizeof(CFStringRef) || !q) return kAudioHardwareBadPropertySizeError;
            U32(CFEqual(*(CFStringRef*)q, CFSTR(MIC_UID)) ? kMic : CFEqual(*(CFStringRef*)q, CFSTR(FEED_UID)) ? kFeed : kAudioObjectUnknown);
        case kAudioPlugInPropertyResourceBundle: STR("");
        default: return kAudioHardwareUnknownPropertyError;
    }
    if (IsDevice(o)) switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass: NEED(4); U32(kAudioObjectClassID);
        case kAudioObjectPropertyClass: NEED(4); U32(kAudioDeviceClassID);
        case kAudioObjectPropertyOwner: NEED(4); U32(kAudioObjectPlugInObject);
        case kAudioObjectPropertyName: if (o == kMic) STR("guBOX Mic"); STR("guBOX Mic Feed");
        case kAudioObjectPropertyManufacturer: STR("guBOX");
        case kAudioDevicePropertyDeviceUID: if (o == kMic) STR(MIC_UID); STR(FEED_UID);
        case kAudioDevicePropertyModelUID: STR("guBOX-Mic");
        case kAudioDevicePropertyTransportType: NEED(4); U32(kAudioDeviceTransportTypeVirtual);
        case kAudioDevicePropertyRelatedDevices: return List(&o, 1, cap, n, b);
        case kAudioDevicePropertyClockDomain: case kAudioDevicePropertyLatency: case kAudioDevicePropertySafetyOffset:
        case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice: NEED(4); U32(0);
        case kAudioDevicePropertyIsHidden: NEED(4); U32(o == kFeed);
        case kAudioDevicePropertyDeviceCanBeDefaultDevice: NEED(4); U32(o == kMic && a->mScope != kAudioObjectPropertyScopeOutput);
        case kAudioDevicePropertyDeviceIsAlive: NEED(4); U32(1);
        case kAudioDevicePropertyDeviceIsRunning: { NEED(4); pthread_mutex_lock(&gLock); UInt32 r = gRunning[o == kFeed] > 0; pthread_mutex_unlock(&gLock); U32(r); }
        case kAudioObjectPropertyControlList: *n = 0; return 0;
        case kAudioObjectPropertyOwnedObjects: case kAudioDevicePropertyStreams:
            if (a->mScope == (o == kMic ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput)) { *n = 0; return 0; }
            { const AudioObjectID stream = o == kMic ? kMicStream : kFeedStream; return List(&stream, 1, cap, n, b); }
        case kAudioDevicePropertyNominalSampleRate: { Float64 r = RATE; PUT(r); }
        case kAudioDevicePropertyAvailableNominalSampleRates: { AudioValueRange r = { RATE, RATE }; PUT(r); }
        case kAudioDevicePropertyZeroTimeStampPeriod: NEED(4); U32(PERIOD);
        case kAudioDevicePropertyPreferredChannelsForStereo: { UInt32 c[2] = { 1, 1 }; PUT(c); }
        case kAudioDevicePropertyPreferredChannelLayout: {
            AudioChannelLayout l = { 0 }; l.mChannelLayoutTag = kAudioChannelLayoutTag_UseChannelDescriptions;
            l.mNumberChannelDescriptions = 1; l.mChannelDescriptions[0].mChannelLabel = kAudioChannelLabel_Mono; PUT(l); }
        default: return kAudioHardwareUnknownPropertyError;
    }
    if (o == kMicStream || o == kFeedStream) switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass: NEED(4); U32(kAudioObjectClassID);
        case kAudioObjectPropertyClass: NEED(4); U32(kAudioStreamClassID);
        case kAudioObjectPropertyOwner: NEED(4); U32(o == kMicStream ? kMic : kFeed);
        case kAudioObjectPropertyOwnedObjects: *n = 0; return 0;
        case kAudioStreamPropertyIsActive: case kAudioStreamPropertyStartingChannel: NEED(4); U32(1);
        case kAudioStreamPropertyDirection: NEED(4); U32(o == kMicStream);
        case kAudioStreamPropertyTerminalType: NEED(4); U32(o == kMicStream ? kAudioStreamTerminalTypeMicrophone : kAudioStreamTerminalTypeSpeaker);
        case kAudioStreamPropertyLatency: NEED(4); U32(0);
        case kAudioStreamPropertyVirtualFormat: case kAudioStreamPropertyPhysicalFormat: { AudioStreamBasicDescription f = Format(); PUT(f); }
        case kAudioStreamPropertyAvailableVirtualFormats: case kAudioStreamPropertyAvailablePhysicalFormats: {
            AudioStreamRangedDescription r = { Format(), { RATE, RATE } }; PUT(r); }
        default: return kAudioHardwareUnknownPropertyError;
    }
    return kAudioHardwareBadObjectError;
}
static Boolean Has(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t p, const AudioObjectPropertyAddress *a) {
    if (o == kAudioObjectPlugInObject && a->mSelector == kAudioPlugInPropertyTranslateUIDToDevice) return true;
    char b[256]; UInt32 n; OSStatus s = Get(o, a, 0, NULL, sizeof b, &n, b); return s == 0;
}
static OSStatus Settable(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t p, const AudioObjectPropertyAddress *a, Boolean *w) {
    if (!Has(d, o, p, a)) return kAudioHardwareUnknownPropertyError; *w = false; return 0;
}
static OSStatus DataSize(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t p, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 *n) {
    if (o == kAudioObjectPlugInObject && a->mSelector == kAudioPlugInPropertyTranslateUIDToDevice) { *n = 4; return 0; }
    char b[256]; return Get(o, a, qs, q, sizeof b, n, b);
}
static OSStatus GetData(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t p, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 cap, UInt32 *n, void *b) { return Get(o, a, qs, q, cap, n, b); }
static OSStatus SetData(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t p, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 s, const void *b) { return kAudioHardwareUnsupportedOperationError; }

static OSStatus Start(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 c) {
    if (!IsDevice(o)) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gLock); gRunning[o == kFeed]++; pthread_mutex_unlock(&gLock); return 0;
}
static OSStatus Stop(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 c) {
    if (!IsDevice(o)) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gLock); if (gRunning[o == kFeed]) gRunning[o == kFeed]--; pthread_mutex_unlock(&gLock); return 0;
}
static OSStatus Zero(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 c, Float64 *s, UInt64 *h, UInt64 *seed) {
    Float64 per = gTicksPerFrame * PERIOD;
    UInt64 k = (UInt64)((Float64)(mach_absolute_time() - gAnchor) / per);
    *s = (Float64)k * PERIOD; *h = gAnchor + (UInt64)((Float64)k * per); *seed = 1; return 0;
}
static OSStatus Will(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 c, UInt32 op, Boolean *w, Boolean *ip) {
    *w = op == (o == kMic ? kAudioServerPlugInIOOperationReadInput : kAudioServerPlugInIOOperationWriteMix); *ip = true; return 0;
}
static OSStatus Edge(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 c, UInt32 op, UInt32 f, const AudioServerPlugInIOCycleInfo *i) { return 0; }
static OSStatus Do(AudioServerPlugInDriverRef d, AudioObjectID o, AudioObjectID st, UInt32 c, UInt32 op, UInt32 f, const AudioServerPlugInIOCycleInfo *i, void *m, void *s) {
    Float32 *b = m;
    if (op == kAudioServerPlugInIOOperationWriteMix) {
        SInt64 t = (SInt64)i->mOutputTime.mSampleTime;
        for (UInt32 k = 0; k < f; k++) gRing[(t + k) & (RING - 1)] = b[k];
        atomic_store(&gEnd, t + f);
    } else if (op == kAudioServerPlugInIOOperationReadInput) {
        SInt64 t = (SInt64)i->mInputTime.mSampleTime, e = atomic_load(&gEnd);
        for (UInt32 k = 0; k < f; k++) { SInt64 x = t + k; b[k] = x >= 0 && x < e && x >= e - RING ? gRing[x & (RING - 1)] : 0; }
    }
    return 0;
}
static AudioServerPlugInDriverInterface gI = { NULL, Query, AddRef, Release, Init, Create, Destroy, Client, Client, Config, Config,
    Has, Settable, DataSize, GetData, SetData, Start, Stop, Zero, Will, Edge, Do, Edge };
static AudioServerPlugInDriverInterface *gP = &gI;
static HRESULT Query(void *d, REFIID id, LPVOID *out) {
    CFUUIDRef u = CFUUIDCreateFromUUIDBytes(NULL, id);
    Boolean ok = CFEqual(u, IUnknownUUID) || CFEqual(u, kAudioServerPlugInDriverInterfaceUUID); CFRelease(u);
    if (!ok) { *out = NULL; return E_NOINTERFACE; } AddRef(d); *out = &gP; return 0;
}
__attribute__((visibility("default"))) void *GuBoxMic_Create(CFAllocatorRef a, CFUUIDRef t) {
    return CFEqual(t, kAudioServerPlugInTypeUUID) ? &gP : NULL;
}
