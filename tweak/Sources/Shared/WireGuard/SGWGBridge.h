// C ABI of the separately loaded Go engine in WireGuard/bridge.go.
// Every returned string is malloc'ed by Go and must be freed with SGWGFree.
#ifndef SGWG_BRIDGE_H
#define SGWG_BRIDGE_H
#include <stdint.h>
#ifdef __APPLE__
#include <sys/socket.h>
#endif

static inline int SGWGSocketDefunct(int fd) {
#ifdef __APPLE__
    // XNU SO_ISDEFUNCT is sticky, unlike the read-and-clear SO_ERROR.
    enum { XNU_SO_ISDEFUNCT = 0x1101 };
    int value = 0;
    socklen_t size = sizeof(value);
    return getsockopt(fd, SOL_SOCKET, XNU_SO_ISDEFUNCT, &value, &size) == 0 && value != 0;
#else
    return 0;
#endif
}

// Shared with cgo: readiness is structural, never a verdict about one destination.
enum SGWGEngineEvent {
    SGWGEngineStopped = 0,
    SGWGEngineAvailable = 1,
    SGWGEngineUnavailable = 2,
    SGWGEngineDestinationFailed = 3,
    SGWGEnginePaused = 4,
    SGWGEngineBindExhausted = 5,
};

#ifdef __cplusplus
extern "C" {
#endif

enum SGWGStartResult {
    SGWGStarted, SGWGStartNetworkUnavailable, SGWGStartRefused, SGWGStartResourceUnavailable
};
char *SGWGInspect(char *text);
// Consumes listenerFD on every outcome. duplicateListener (int (*)(void))
// returns another owned duplicate on the same port, or -1 to retry.
enum SGWGStartResult SGWGStart(char *text, char *user, char *pass, int listenerFD, uintptr_t duplicateListener);
void SGWGStop(void);
char *SGWGStatus(void);
void SGWGSetStateCallback(uintptr_t callback, uintptr_t admitted);
int SGWGRebind(void);
int SGWGSetPaused(int paused);
char *SGWGLookup(char *host);
char *SGWGResolve(char *host);
char *SGWGRedact(char *text);
void SGWGFree(char *p);

// The versioned table is the sole exported symbol of the engine dylib.
// Derive its types from the declarations shared with cgo.
enum { SGWGEngineABIVersion = 4 };
struct SGWGAPI {
    uint32_t version;
    uint32_t size;
    __typeof__(&SGWGInspect) inspect;
    __typeof__(&SGWGStart) start;
    __typeof__(&SGWGSetStateCallback) setCallback;
    __typeof__(&SGWGStatus) status;
    __typeof__(&SGWGRebind) rebind;
    __typeof__(&SGWGLookup) lookup;
    __typeof__(&SGWGStop) stop;
    __typeof__(&SGWGRedact) redact;
    __typeof__(&SGWGFree) freeString;
    __typeof__(&SGWGSetPaused) setPaused;
};
extern const struct SGWGAPI SGWGEngineV4;

#ifdef __cplusplus
}
#endif

#endif
