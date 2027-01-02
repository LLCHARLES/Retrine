#import "Redesigned/Kit/SGRLeadingStar.h"

BOOL fixtureLeadingStar;
BOOL SGRLeadingStarOn(void) { return fixtureLeadingStar; }
BOOL SGRCanMoveSavedControl(UIView *control) {
    return ![control.accessibilityIdentifier isEqual:@"Components.UI.CurationButton"];
}
