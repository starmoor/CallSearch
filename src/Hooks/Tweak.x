// CallSearch Recents & Contact Header Hook 薄胶水层：
// 仅负责 Logos Hook 路由与最小事件转发，业务逻辑下沉至 NXRecentsHookCoordinator 与 NXRecentsMultiSelectController。

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "NXCallHistoryEngine.h"
#import "NXCallDiag.h"
#import "NXRecentsHookCoordinator.h"
#import "NXRecentsMultiSelectController.h"

@interface MPRecentsTableViewController : UITableViewController
@end

@interface MPRecentsContactHeaderViewController : UIViewController
@end

%group MPRecentsHook

%hook MPRecentsTableViewController

- (void)viewDidLoad {
    %orig;
    [NXRecentsHookCoordinator attachSearchHeaderIfNeeded:self];
    UITableView *tv = [NXRecentsHookCoordinator tableViewForController:self];
    [[NXRecentsMultiSelectController controllerForRecentsViewController:self] attachToTableViewIfNeeded:tv];
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [NXRecentsHookCoordinator attachSearchHeaderIfNeeded:self];
    [[NXCallHistoryEngine sharedEngine] reloadIfNeededWithCompletion:nil];
    NXRecentsMultiSelectController *multi = [NXRecentsMultiSelectController controllerForRecentsViewController:self];
    [multi attachToTableViewIfNeeded:[NXRecentsHookCoordinator tableViewForController:self]];
    [multi handleViewWillAppear];
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    [[NXRecentsMultiSelectController controllerForRecentsViewController:self] handleViewWillDisappear];
}

- (void)viewDidLayoutSubviews {
    %orig;
    [NXRecentsHookCoordinator syncSearchHeaderFrameIfNeeded:self];
}

- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    UITableView *tv = [NXRecentsHookCoordinator tableViewForController:self];
    NXRecentsMultiSelectController *multi = [NXRecentsMultiSelectController controllerForRecentsViewController:self];
    [multi attachToTableViewIfNeeded:tv];
    if (tv) {
        tv.allowsMultipleSelectionDuringEditing = YES;
    }
    %orig;
    if (tv) {
        tv.allowsMultipleSelectionDuringEditing = YES;
    }
    [multi handleEditingChanged:editing animated:animated];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.isEditing) {
        [[NXRecentsMultiSelectController controllerForRecentsViewController:self] handleSelectionChanged];
        return;
    }
    %orig;
}

%end

%end

%group MPRecentsHeaderHook

%hook MPRecentsContactHeaderViewController

- (void)viewDidLoad {
    %orig;
    [NXRecentsHookCoordinator attachInlineHistoryCardIfNeeded:self];
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [NXRecentsHookCoordinator attachInlineHistoryCardIfNeeded:self];
    [NXRecentsHookCoordinator refreshInlineHistoryCard:self];
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [NXRecentsHookCoordinator syncInlineCardAppearanceAndHeight:self];
}

%end

%end

%group NavFallbackHook

%hook UINavigationController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    UIViewController *topVC = self.topViewController;
    if (topVC) {
        NSString *clsName = NSStringFromClass([topVC class]);
        if ([clsName rangeOfString:@"Recents" options:NSCaseInsensitiveSearch].location != NSNotFound) {
            [NXRecentsHookCoordinator attachSearchHeaderIfNeeded:topVC];
        }
    }
}

%end

%end

%ctor {
    @autoreleasepool {
        NXCallDiagInstallIfNeeded();
        Class recentsCls = objc_getClass("MPRecentsTableViewController");
        BOOL hasRecents = (recentsCls != Nil);
        if (hasRecents) {
            [NXRecentsHookCoordinator installRecentsMultiSelectDelegatesOnClass:recentsCls];
            %init(MPRecentsHook);
        }
        BOOL hasHeader = (objc_getClass("MPRecentsContactHeaderViewController") != Nil);
        if (hasHeader) {
            %init(MPRecentsHeaderHook);
        }
        %init(NavFallbackHook);
        NXCallDiagRecordHookGroup(@"MPRecentsHook", hasRecents);
        NXCallDiagRecordHookGroup(@"MPRecentsHeaderHook", hasHeader);
        NXCallDiagRecordHookGroup(@"NavFallbackHook", YES);
        NXCallLog(@"ctor: recents=%d header=%d navFallback=1", hasRecents, hasHeader);
    }
}
