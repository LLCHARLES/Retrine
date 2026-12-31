#import "LikedFilters.h"
#import "LikedOptions.h"
#import "FilterScan.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"

SGModRow *SGTitleIndexRow(BOOL liked) {
    return SGAppliesAtOnce(SGOptionRow(liked ? SGL(@"liked.index.liked", @"Title index in Liked Songs")
        : SGL(@"liked.index.playlist", @"Title index in playlists"),
        SGL(@"liked.index.hint", @"Tap or drag along the alphabet to jump to a song. Takes effect next time you open the list."),
        liked ? SGKeyLikedIndex : SGKeyPlaylistIndex));
}

static NSArray *edited(NSString *previous, NSString *name) {
    NSMutableArray *names = [SGLikedNames() mutableCopy];
    if (previous) {
        NSUInteger index = [names indexOfObject:previous];
        if (index == NSNotFound) return nil;
        names[index] = name;
    } else [names addObject:name];
    return SGLikedNamesValid(names) ? names : nil;
}

void SGRemoveLikedFilter(NSString *name) {
    NSMutableArray *names = [SGLikedNames() mutableCopy];
    [names removeObject:name];
    [NSUserDefaults.standardUserDefaults setObject:names forKey:SGKeyLikedFilterNames];
    SGLikedForgetFilter(name);
}

void SGEditLikedFilter(UIViewController *page, NSString *previous, void (^saved)(NSString *)) {
    NSString *title = previous ? SGL(@"liked.filters.rename", @"Rename filter") : SGL(@"liked.filters.add", @"Add filter");
    NSString *hint = [NSString stringWithFormat:SGL(@"liked.filters.hint", @"Enter a genre or mood, up to %d characters. Changing the name clears saved matches."), SGFilterNameLength];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:hint preferredStyle:UIAlertControllerStyleAlert];
    __weak UIAlertController *weak = alert;
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *name = [weak.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSArray *names = edited(previous, name);
        if (!names) return;
        [NSUserDefaults.standardUserDefaults setObject:names forKey:SGKeyLikedFilterNames];
        if (previous) SGLikedForgetFilter(previous);
        saved(name);
    }];
    save.enabled = NO;
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = SGL(@"liked.filters.example", @"e.g. rage rap");
        field.text = previous;
        [field addAction:[UIAction actionWithHandler:^(UIAction *action) {
            NSString *name = [weak.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            save.enabled = ![name isEqual:previous] && edited(previous, name) != nil;
        }] forControlEvents:UIControlEventEditingChanged];
    }];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:save];
    SGPresentDark(alert);
    [page presentViewController:alert animated:YES completion:nil];
}

@interface SGLikedFilterSettings : SGModPage
@end
@implementation SGLikedFilterSettings
- (instancetype)init {
    if (!(self = [super initWithTitle:SGL(@"liked.filters", @"Custom filters") intro:nil sections:@[] footer:nil])) return nil;
    [self rebuild];
    return self;
}
- (void)rebuild {
    SGModRow *on = SGAppliesAtOnce(SGOptionRow(SGL(@"liked.filters", @"Custom filters"),
        SGL(@"liked.filters.detail", @"Add your own genre and mood filters next time you open Liked Songs."), SGKeyLikedFilters));
    NSArray *services = [@[@"apple"] arrayByAddingObjectsFromArray:SGAIListProviders()];
    NSMutableArray *labels = [NSMutableArray array];
    for (NSString *service in services) [labels addObject:SGLikedServiceName(service)];
    SGModRow *service = SGMenuRow(SGL(@"liked.filters.service", @"AI service"), labels, ^NSString *{
        return SGLikedServiceName(SGLikedService()) ?: SGL(@"common.off", @"Off");
    }, ^(NSInteger index) {
        NSString *choice = services[index];
        [NSUserDefaults.standardUserDefaults setObject:choice forKey:SGKeyLikedFilterService];
        NSString *problem = SGLikedServiceProblem(choice);
        if (problem) SGPresentInformation(SGTopController(), labels[index], problem);
    });
    service.searchIdentifier = SGKeyLikedFilterService;
    service.subtitle = SGL(@"liked.filters.privacy", @"Apple Intelligence works on this device. Cloud services receive your filter name, song titles and artists only when you confirm a scan. Manage keys in Mod Settings › API keys.");
    __weak typeof(self) weak = self;
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *name in SGLikedNames()) {
        SGModRow *row = SGActionRow(name, nil, ^{
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:name message:nil preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"liked.filters.rename", @"Rename filter") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                SGEditLikedFilter(weak, name, ^(NSString *saved) { [weak rebuild]; });
            }]];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.remove", @"Remove") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                SGRemoveLikedFilter(name);
                [weak rebuild];
            }]];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
            SGPresentDark(alert);
            [weak presentViewController:alert animated:YES completion:nil];
        });
        row.searchExcluded = YES;
        [rows addObject:row];
    }
    if (rows.count < SGFilterLimit)
        [rows addObject:SGSearchIdentified(SGActionRow(SGL(@"liked.filters.add", @"Add filter"), nil, ^{
            SGEditLikedFilter(weak, nil, ^(NSString *saved) { [weak rebuild]; });
        }), SGKeyLikedFilterNames)];
    [self updateIntro:nil sections:@[SGSection(nil, @[on, service]), SGSection(SGL(@"liked.filters.manage", @"Manage filters"), rows)]];
}
@end

SGModRow *SGLikedFiltersRow(void) {
    return SGSearchIdentified(SGPageRow(SGL(@"liked.filters", @"Custom filters"), ^UIViewController *{
        return [SGLikedFilterSettings new];
    }), @"page.likedFilters");
}
