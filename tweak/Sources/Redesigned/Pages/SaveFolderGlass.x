#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Shared/WireGuard/SGWGABI.h"
#import "SavedInSheet.h"

static Class resolveClass(const char *mangled, NSString *demangled) {
    return (mangled ? objc_getClass(mangled) : Nil) ?: (demangled ? NSClassFromString(demangled) : Nil);
}

%group SGRSavedInExpansion
%hook _TtC22NavigationUI_SheetImpl20TransitionController
- (void)sheetPresentationControllerDidChangeSelectedDetentIdentifier:(UISheetPresentationController *)sheet {
    if ([sheet.selectedDetentIdentifier isEqual:@"expansionThreshold"] && SGRSavedInPresentation(sheet)) {
        // Spotify removes the active detent before its own animated selection.
        [sheet animateChanges:^{
            %orig;
        }];
    } else {
        %orig;
    }
}
%end
%end

%group SGRSavedInBacking
%hook _TtC22NavigationUI_SheetImpl27SheetPresentationController
- (void)containerViewDidLayoutSubviews {
    %orig;
    UISheetPresentationController *sheet = (UISheetPresentationController *)self;
    if (SGRSavedInSurfacePresentation(sheet)) SGRSavedInStylePresentation(sheet);
}
%end
%end

// The Saved in / Add-to-Playlist sheet (SavedInSheet.h) across both iOS 26+ and < iOS 26.
// Hooks container, main view, table, and table cells with mangled-first lookups so the sheet surface,
// top bar controls, header, playlist rows, New playlist glass tile, Done button, and selection marks
// all run reliably regardless of Swift demangling or layout order.
%ctor {
    if (!SGRedesignedUI()) return;
    BOOL legacy = SGBelowiOS26();
    Class containerVC = resolveClass("_TtC34PlaylistCuration_AddToPlaylistImpl26ATPContainerViewController",
                                     @"PlaylistCuration_AddToPlaylistImpl.ATPContainerViewController");
    Class containerView = SGFileprivateViewClass("_TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView",
                                                 UIView.class);
    Class mainView = resolveClass("_TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView",
                                  @"PlaylistCuration_AddToPlaylistImpl.ATPMainView");
    Class tableView = resolveClass("_TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView",
                                   @"PlaylistCuration_AddToPlaylistImpl.ATPTableView");
    Class cellClass = resolveClass("SPTEncoreTableViewCell", @"SPTEncoreTableViewCell");
    Class transition = resolveClass("_TtC22NavigationUI_SheetImpl20TransitionController",
                                    @"NavigationUI_SheetImpl.TransitionController");
    SEL selection = @selector(sheetPresentationControllerDidChangeSelectedDetentIdentifier:);
    if (!legacy && [containerVC isSubclassOfClass:UIViewController.class] &&
        SGWGMethodMatches(class_getInstanceMethod(transition, selection), "v", @[@"@"])) {
        %init(SGRSavedInExpansion, _TtC22NavigationUI_SheetImpl20TransitionController = transition);
    }
    Class presentation = resolveClass("_TtC22NavigationUI_SheetImpl27SheetPresentationController",
                                      @"NavigationUI_SheetImpl.SheetPresentationController");
    SEL layout = @selector(containerViewDidLayoutSubviews);
    if (!legacy && [containerVC isSubclassOfClass:UIViewController.class] &&
        [presentation isSubclassOfClass:UISheetPresentationController.class] &&
        SGWGMethodMatches(class_getInstanceMethod(presentation, layout), "v", @[])) {
        %init(SGRSavedInBacking, _TtC22NavigationUI_SheetImpl27SheetPresentationController = presentation);
    }
    SGLog(@"redesign saved in: hooks containerVC=%d container=%d main=%d table=%d cell=%d legacy=%d",
          containerVC != Nil, containerView != Nil, mainView != Nil, tableView != Nil, cellClass != Nil, legacy);

    if (containerView) {
        SGRPassView(containerView, ^(UIView *v) {
            SGRSavedInStyleContainer(v);
        });
    } else {
        SGRPassController(containerVC, ^(UIViewController *c) {
            if (c.viewIfLoaded) SGRSavedInStyleContainer(c.viewIfLoaded);
        });
    }
    SGRPassView(mainView, ^(UIView *v) {
        SGRSavedInStyleSheet(v);
    });
    SGRPassView(tableView, ^(UIView *v) {
        if ([v isKindOfClass:UITableView.class]) SGRSavedInStyleList((UITableView *)v);
    });
    SGRPassView(cellClass, ^(UIView *v) {
        if ([v isKindOfClass:UITableViewCell.class]) SGRSavedInStyleCell((UITableViewCell *)v);
    });
}
