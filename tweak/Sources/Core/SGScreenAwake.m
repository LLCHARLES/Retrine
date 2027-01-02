#import "SGScreenAwake.h"
#import <UIKit/UIKit.h>

void SGHoldAwake(id holder, BOOL hold) {
    if (!holder) return;
    static NSHashTable *holders;
    static BOOL holding, wasDisabled;
    if (!holders) holders = [NSHashTable hashTableWithOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality];
    if (hold) [holders addObject:holder];
    else [holders removeObject:holder];

    // A dying holder may already be absent; the host can also reset the timer between requests.
    BOOL awake = holders.allObjects.count > 0;
    UIApplication *app = UIApplication.sharedApplication;
    if (awake == holding && (!awake || app.idleTimerDisabled)) return;
    holding = awake;
    if (awake) {
        wasDisabled = app.idleTimerDisabled;
        app.idleTimerDisabled = YES;
    } else if (!wasDisabled) app.idleTimerDisabled = NO;
}
