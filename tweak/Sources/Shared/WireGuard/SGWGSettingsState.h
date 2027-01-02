#import "SGWGCore.h"

// Some tunnel resolvers map www.google.com to a special-use network.
static NSString *const SGWGConnectivityURL = @"https://connectivitycheck.gstatic.com/generate_204";

dispatch_block_t SGWGRecoveryPresentationCompletion(BOOL *restartRequired);
BOOL SGWGExternalRoutePending(NSString *kind);
NSData *SGWGConnectionIdentity(void);
SGWGFailureReason SGWGReadSettingsSnapshot(NSString *kind, OSStatus *credentialStatus,
                                          BOOL *hasStoredCredential, NSDictionary **profileSummary);
