#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/SGSigningIdentity.h"

static inline void SGPresentAppIconError(NSString *bundleID) {
    NSString *appID = SGSigningAppIdentifier();
    NSString *message;
    if (SGSigningMismatch(appID, bundleID)) {
        SGLog(@"app icon: installed as %@ but signed under %@", bundleID, appID);
        message = [NSString stringWithFormat:SGL(@"settings.appicon.error.mismatch.message",
            @"Spotify is installed as %@ but signed with the App ID %@. iOS blocks icon changes until you "
            @"sign Spotify again with a matching Bundle ID and reinstall it."), bundleID, appID];
    } else {
        message = SGL(@"settings.appicon.error.alert.message", @"iOS did not let Spotify change the icon. Open Spotify from the Home Screen, then try again.");
    }
    SGPresentInformation(SGTopController(), SGL(@"settings.appicon.error.alert.title", @"The Icon Did Not Change"), message);
}
