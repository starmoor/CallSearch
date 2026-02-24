#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface NXRecentsMultiSelectController : NSObject <UIGestureRecognizerDelegate>

/// YES: left toolbar button toggles Select All / Deselect All (for filtered search results).
/// NO (default): left toolbar button clears current selection (for full Recents list).
@property (nonatomic, assign) BOOL showsSelectAllButton;

/// YES: adds bottom contentInset to tableView while toolbar is visible (for full-screen views without a tab bar).
@property (nonatomic, assign) BOOL adjustsTableBottomInset;

/// Optional custom delete handler receiving selected index paths sorted descending.
/// When nil, performs native MPRecentsTableViewController batch deletion + archive cleanup.
@property (nonatomic, copy, nullable) void (^onDeleteIndexPaths)(NSArray<NSIndexPath *> *sortedDescIndexPaths);

+ (instancetype)controllerForRecentsViewController:(UIViewController *)vc;

- (void)attachToTableViewIfNeeded:(UITableView *)tableView;
- (void)handleEditingChanged:(BOOL)editing animated:(BOOL)animated;
- (void)handleSelectionChanged;
- (void)handleViewWillAppear;
- (void)handleViewWillDisappear;

@end

NS_ASSUME_NONNULL_END
