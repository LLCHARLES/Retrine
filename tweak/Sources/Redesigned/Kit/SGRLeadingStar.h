#import "SGRRefinements.h"

BOOL SGRSetLeadingStar(UIView *cell, const void *key, UIView *row, BOOL liked);
BOOL SGRConcealSavedMark(UIView *cell, const void *key, UIView *row);
void SGRForgetLeadingStar(UIView *cell, const void *key);
BOOL SGRLeadingStarSuppresses(UIView *control);
BOOL SGRLeadingStarFits(UIView *row, UIView *rank);
BOOL SGRSavedControl(UIView *view, BOOL includeAdded);

BOOL SGRCanMoveSavedControl(UIView *control);
BOOL SGRSavedControlChanged(UIView *control);
