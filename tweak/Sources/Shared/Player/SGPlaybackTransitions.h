#import <Foundation/Foundation.h>

// Main thread only. Times are relative to the oldest retained scalar transition.
FOUNDATION_EXPORT NSString *SGPlaybackTransitionDiagnostics(void);
FOUNDATION_EXPORT uint64_t SGPlaybackTransitionOriginNS(void);
FOUNDATION_EXPORT NSString *SGTransportDiagnostics(void);
