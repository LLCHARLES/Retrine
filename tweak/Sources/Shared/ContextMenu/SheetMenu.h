#import <UIKit/UIKit.h>

void SGSheetMenuUpdate(UITableView *table, NSString *layoutKey, NSDictionary<NSString *, dispatch_block_t> *actions);
// NO when installing or removing our own row order.
BOOL SGSheetMenuWillReload(UITableView *table);
void SGSheetMenuDidDisappear(UITableView *table);
BOOL SGSheetMenuRead(UITableView *table);
