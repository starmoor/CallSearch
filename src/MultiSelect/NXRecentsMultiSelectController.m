#import "NXRecentsMultiSelectController.h"
#import "NXCallUtils.h"
#import "NXCallHistoryEngine.h"
#import <objc/message.h>
#import <objc/runtime.h>

static const void *kNXMultiSelectControllerKey = &kNXMultiSelectControllerKey;
static CGFloat const kCheckmarkGutterWidth = 56.0;
static CGFloat const kToolbarHeight = 49.0;



@implementation NXRecentsMultiSelectController {
    __weak UIViewController *_vc;
    __weak UITableView *_tableView;

    UIPanGestureRecognizer *_dragSelectGesture;
    UISelectionFeedbackGenerator *_feedback;
    BOOL _dragSelectingMode;
    NSIndexPath *_lastDraggedIndexPath;
    NSMutableSet<NSIndexPath *> *_dragSelectedSet;
    NSUInteger _dragTotalRows;

    UIView *_bottomBarContainer;
    UIToolbar *_toolbar;
    UIBarButtonItem *_leftActionItem;
    UIBarButtonItem *_deleteItem;
    BOOL _appliedBottomInset;
}

+ (instancetype)controllerForRecentsViewController:(UIViewController *)vc {
    NXRecentsMultiSelectController *ctrl = objc_getAssociatedObject(vc, kNXMultiSelectControllerKey);
    if (!ctrl) {
        ctrl = [[NXRecentsMultiSelectController alloc] initWithViewController:vc];
        objc_setAssociatedObject(vc, kNXMultiSelectControllerKey, ctrl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return ctrl;
}

- (instancetype)initWithViewController:(UIViewController *)vc {
    self = [super init];
    if (self) {
        _vc = vc;
    }
    return self;
}

- (void)dealloc {
    if (_dragSelectGesture && _tableView) {
        [_tableView removeGestureRecognizer:_dragSelectGesture];
    }
    [_bottomBarContainer removeFromSuperview];
}

#pragma mark - Setup

- (void)attachToTableViewIfNeeded:(UITableView *)tableView {
    if (!tableView) return;
    tableView.allowsMultipleSelectionDuringEditing = YES;

    if (_tableView == tableView && _dragSelectGesture) return;

    if (_dragSelectGesture && _tableView) {
        [_tableView removeGestureRecognizer:_dragSelectGesture];
    }
    _tableView = tableView;

    _dragSelectGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleDragSelectPan:)];
    _dragSelectGesture.delegate = self;
    _dragSelectGesture.maximumNumberOfTouches = 1;
    [tableView addGestureRecognizer:_dragSelectGesture];
}

#pragma mark - Editing Lifecycle

- (void)handleEditingChanged:(BOOL)editing animated:(BOOL)animated {
    UITableView *tv = _tableView;
    if (tv) {
        tv.allowsMultipleSelectionDuringEditing = YES;
    }

    if (editing) {
        [self showBottomBarAnimated:animated];
        [self updateToolbarState];
    } else {
        [self hideBottomBarAnimated:animated];
    }
}

- (void)handleSelectionChanged {
    [self updateToolbarState];
}

- (void)handleViewWillAppear {
    UIViewController *vc = _vc;
    if (vc && vc.isEditing) {
        [self showBottomBarAnimated:NO];
        [self updateToolbarState];
    }
}

- (void)handleViewWillDisappear {
    [self hideBottomBarAnimated:NO];
}

#pragma mark - Bottom Toolbar

- (UIView *)toolbarHostView {
    UIViewController *vc = _vc;
    if (!vc) return nil;
    if (vc.tabBarController.view) return vc.tabBarController.view;
    if (vc.navigationController.view) return vc.navigationController.view;
    return vc.view;
}

- (void)ensureBottomBarBuilt {
    if (_bottomBarContainer) return;

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial];
    UIVisualEffectView *bg = [[UIVisualEffectView alloc] initWithEffect:blur];
    bg.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *hairline = [[UIView alloc] init];
    hairline.translatesAutoresizingMaskIntoConstraints = NO;
    hairline.backgroundColor = [UIColor separatorColor];

    _toolbar = [[UIToolbar alloc] init];
    _toolbar.accessibilityIdentifier = @"callsearch.multiSelect.toolbar";
    _toolbar.translatesAutoresizingMaskIntoConstraints = NO;
    UIToolbarAppearance *appearance = [[UIToolbarAppearance alloc] init];
    [appearance configureWithTransparentBackground];
    _toolbar.standardAppearance = appearance;
    if (@available(iOS 15.0, *)) {
        _toolbar.scrollEdgeAppearance = appearance;
    }

    _leftActionItem = [[UIBarButtonItem alloc] initWithTitle:self.showsSelectAllButton ? NXLoc(@"全选", @"Select All") : NXLoc(@"取消选择", @"Deselect")
                                                       style:UIBarButtonItemStylePlain
                                                      target:self
                                                      action:@selector(handleLeftActionTapped)];
    _leftActionItem.accessibilityIdentifier = @"callsearch.multiSelect.selectAll";

    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
                                                                          target:nil
                                                                          action:nil];

    _deleteItem = [[UIBarButtonItem alloc] initWithTitle:NXLoc(@"删除", @"Delete")
                                                   style:UIBarButtonItemStylePlain
                                                  target:self
                                                  action:@selector(handleDeleteTapped)];
    _deleteItem.tintColor = [UIColor systemRedColor];
    _deleteItem.enabled = NO;
    _deleteItem.accessibilityIdentifier = @"callsearch.multiSelect.delete";

    _toolbar.items = @[_leftActionItem, flex, _deleteItem];

    UIView *container = [[UIView alloc] init];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:bg];
    [container addSubview:hairline];
    [container addSubview:_toolbar];

    [NSLayoutConstraint activateConstraints:@[
        [bg.topAnchor constraintEqualToAnchor:container.topAnchor],
        [bg.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [bg.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [bg.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],

        [hairline.topAnchor constraintEqualToAnchor:container.topAnchor],
        [hairline.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [hairline.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [hairline.heightAnchor constraintEqualToConstant:1.0 / [UIScreen mainScreen].scale],

        [_toolbar.topAnchor constraintEqualToAnchor:container.topAnchor],
        [_toolbar.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [_toolbar.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [_toolbar.heightAnchor constraintEqualToConstant:kToolbarHeight],
    ]];

    _bottomBarContainer = container;
}

- (void)applyTableBottomInsetIfNeeded:(BOOL)visible {
    if (!self.adjustsTableBottomInset) return;
    UITableView *tv = _tableView;
    if (!tv) return;

    if (visible && !_appliedBottomInset) {
        UIEdgeInsets inset = tv.contentInset;
        inset.bottom += kToolbarHeight;
        tv.contentInset = inset;
        UIEdgeInsets ind = tv.verticalScrollIndicatorInsets;
        ind.bottom += kToolbarHeight;
        tv.verticalScrollIndicatorInsets = ind;
        _appliedBottomInset = YES;
    } else if (!visible && _appliedBottomInset) {
        UIEdgeInsets inset = tv.contentInset;
        inset.bottom = MAX(0.0, inset.bottom - kToolbarHeight);
        tv.contentInset = inset;
        UIEdgeInsets ind = tv.verticalScrollIndicatorInsets;
        ind.bottom = MAX(0.0, ind.bottom - kToolbarHeight);
        tv.verticalScrollIndicatorInsets = ind;
        _appliedBottomInset = NO;
    }
}

- (void)showBottomBarAnimated:(BOOL)animated {
    UIView *host = [self toolbarHostView];
    if (!host) return;

    [self ensureBottomBarBuilt];
    if (_bottomBarContainer.superview != host) {
        [_bottomBarContainer removeFromSuperview];
        [host addSubview:_bottomBarContainer];

        [NSLayoutConstraint activateConstraints:@[
            [_bottomBarContainer.leadingAnchor constraintEqualToAnchor:host.leadingAnchor],
            [_bottomBarContainer.trailingAnchor constraintEqualToAnchor:host.trailingAnchor],
            [_bottomBarContainer.bottomAnchor constraintEqualToAnchor:host.bottomAnchor],
            [_toolbar.bottomAnchor constraintEqualToAnchor:host.safeAreaLayoutGuide.bottomAnchor],
        ]];
        [host layoutIfNeeded];
    }

    [host bringSubviewToFront:_bottomBarContainer];
    _bottomBarContainer.hidden = NO;
    [self applyTableBottomInsetIfNeeded:YES];

    if (animated) {
        _bottomBarContainer.alpha = 0.0;
        __weak typeof(self) weakSelf = self;
        [UIView animateWithDuration:0.2 animations:^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf) {
                strongSelf->_bottomBarContainer.alpha = 1.0;
            }
        }];
    } else {
        _bottomBarContainer.alpha = 1.0;
    }
}

- (void)hideBottomBarAnimated:(BOOL)animated {
    [self applyTableBottomInsetIfNeeded:NO];
    if (!_bottomBarContainer || !_bottomBarContainer.superview) return;

    if (animated) {
        __weak typeof(self) weakSelf = self;
        [UIView animateWithDuration:0.18 animations:^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf) {
                strongSelf->_bottomBarContainer.alpha = 0.0;
            }
        } completion:^(BOOL finished) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (finished && strongSelf && !strongSelf->_vc.isEditing) {
                strongSelf->_bottomBarContainer.hidden = YES;
                [strongSelf->_bottomBarContainer removeFromSuperview];
            }
        }];
    } else {
        _bottomBarContainer.alpha = 0.0;
        _bottomBarContainer.hidden = YES;
        [_bottomBarContainer removeFromSuperview];
    }
}

- (NSUInteger)totalSelectableRowCount {
    UITableView *tv = _tableView;
    if (!tv) return 0;
    NSInteger sections = [tv numberOfSections];
    NSUInteger total = 0;
    for (NSInteger s = 0; s < sections; s++) {
        total += (NSUInteger)[tv numberOfRowsInSection:s];
    }
    return total;
}

- (void)updateToolbarState {
    UITableView *tv = _tableView;
    [self updateToolbarStateWithSelectedCount:tv.indexPathsForSelectedRows.count
                                    totalRows:[self totalSelectableRowCount]];
}

- (void)updateToolbarStateWithSelectedCount:(NSUInteger)selectedCount totalRows:(NSUInteger)totalRows {
    _deleteItem.enabled = (selectedCount > 0);
    _deleteItem.title = selectedCount > 0
        ? [NSString stringWithFormat:NXLoc(@"删除 (%lu)", @"Delete (%lu)"), (unsigned long)selectedCount]
        : NXLoc(@"删除", @"Delete");

    if (self.showsSelectAllButton) {
        _leftActionItem.enabled = (totalRows > 0);
        _leftActionItem.title = (totalRows > 0 && selectedCount >= totalRows) ? NXLoc(@"取消全选", @"Deselect All") : NXLoc(@"全选", @"Select All");
    } else {
        _leftActionItem.enabled = (selectedCount > 0);
        _leftActionItem.title = NXLoc(@"取消选择", @"Deselect");
    }
}

#pragma mark - Toolbar Actions

- (void)handleLeftActionTapped {
    UITableView *tv = _tableView;
    if (!tv) return;

    if (!self.showsSelectAllButton) {
        for (NSIndexPath *ip in [tv.indexPathsForSelectedRows copy]) {
            [tv deselectRowAtIndexPath:ip animated:NO];
        }
        [self updateToolbarState];
        return;
    }

    NSUInteger totalRows = [self totalSelectableRowCount];
    if (totalRows == 0) return;

    BOOL shouldDeselectAll = (tv.indexPathsForSelectedRows.count >= totalRows);
    NSInteger sections = [tv numberOfSections];
    for (NSInteger s = 0; s < sections; s++) {
        NSInteger rows = [tv numberOfRowsInSection:s];
        for (NSInteger r = 0; r < rows; r++) {
            NSIndexPath *ip = [NSIndexPath indexPathForRow:r inSection:s];
            if (shouldDeselectAll) {
                [tv deselectRowAtIndexPath:ip animated:NO];
            } else {
                [tv selectRowAtIndexPath:ip animated:NO scrollPosition:UITableViewScrollPositionNone];
            }
        }
    }
    [self updateToolbarState];
}

- (void)handleDeleteTapped {
    UIViewController *vc = _vc;
    UITableView *tv = _tableView;
    if (!vc || !tv) return;

    NSArray<NSIndexPath *> *selected = [tv indexPathsForSelectedRows];
    if (selected.count == 0) return;

    NSString *actionTitle = [NSString stringWithFormat:NXLoc(@"删除 %lu 条通话记录", @"Delete %lu Calls"), (unsigned long)selected.count];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:actionTitle
                                              style:UIAlertActionStyleDestructive
                                            handler:^(__unused UIAlertAction *action) {
        [weakSelf performBatchDeleteForIndexPaths:selected];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:NXLoc(@"取消", @"Cancel")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];

    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.barButtonItem = _deleteItem;
    }
    [vc presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - Batch Deletion

- (nullable id)recentCallForIndexPath:(NSIndexPath *)indexPath {
    UIViewController *vc = _vc;
    if (!vc || !indexPath) return nil;

    SEL atTableIndexSel = NSSelectorFromString(@"recentCallAtTableViewIndex:");
    if ([vc respondsToSelector:atTableIndexSel]) {
        @try {
            return ((id (*)(id, SEL, NSInteger))objc_msgSend)(vc, atTableIndexSel, indexPath.row);
        } @catch (__unused NSException *ex) {}
    }

    id calls = NXSafeKVC(vc, @"recentCalls");
    if ([calls isKindOfClass:[NSArray class]] && indexPath.row >= 0 && (NSUInteger)indexPath.row < [(NSArray *)calls count]) {
        return [(NSArray *)calls objectAtIndex:(NSUInteger)indexPath.row];
    }
    return nil;
}

- (void)collectUniqueIdsFromRecentCall:(id)call intoSet:(NSMutableSet<NSString *> *)uniqueIds {
    if (!call) return;

    id uid = NXSafeKVC(call, @"uniqueId");
    if ([uid isKindOfClass:[NSString class]] && [(NSString *)uid length] > 0) {
        [uniqueIds addObject:uid];
    }

    id occurrences = NXSafeKVC(call, @"callOccurrences");
    if ([occurrences isKindOfClass:[NSArray class]]) {
        for (id occ in (NSArray *)occurrences) {
            if ([occ isKindOfClass:[NSDictionary class]]) {
                NSDictionary *dict = (NSDictionary *)occ;
                for (NSString *key in @[@"kCHCallOccurrenceUniqueIdKey", @"uniqueId", @"kCHCoalescedCallOccurrenceUniqueIdKey"]) {
                    id occUid = dict[key];
                    if ([occUid isKindOfClass:[NSString class]] && [(NSString *)occUid length] > 0) {
                        [uniqueIds addObject:occUid];
                    }
                }
            } else {
                id occUid = NXSafeKVC(occ, @"uniqueId");
                if ([occUid isKindOfClass:[NSString class]] && [(NSString *)occUid length] > 0) {
                    [uniqueIds addObject:occUid];
                }
            }
        }
    }
}

- (void)performBatchDeleteForIndexPaths:(NSArray<NSIndexPath *> *)indexPaths {
    UIViewController *vc = _vc;
    UITableView *tv = _tableView;
    if (!vc || !tv || indexPaths.count == 0) return;

    NSArray<NSIndexPath *> *sortedDesc = [indexPaths sortedArrayUsingComparator:^NSComparisonResult(NSIndexPath *a, NSIndexPath *b) {
        if (a.section != b.section) return (a.section > b.section) ? NSOrderedAscending : NSOrderedDescending;
        if (a.row != b.row) return (a.row > b.row) ? NSOrderedAscending : NSOrderedDescending;
        return NSOrderedSame;
    }];

    if (self.onDeleteIndexPaths) {
        self.onDeleteIndexPaths(sortedDesc);
        return;
    }

    NSMutableArray *callsToDelete = [NSMutableArray arrayWithCapacity:sortedDesc.count];
    NSMutableSet<NSString *> *uniqueIds = [NSMutableSet set];
    for (NSIndexPath *ip in sortedDesc) {
        id call = [self recentCallForIndexPath:ip];
        if (call) {
            [callsToDelete addObject:call];
            [self collectUniqueIdsFromRecentCall:call intoSet:uniqueIds];
        }
    }

    BOOL deletedViaNative = NO;
    SEL removeAtIndexPathsSel = NSSelectorFromString(@"removeRecentCallsAtIndexPaths:");
    if ([vc respondsToSelector:removeAtIndexPathsSel]) {
        @try {
            ((void (*)(id, SEL, id))objc_msgSend)(vc, removeAtIndexPathsSel, sortedDesc);
            deletedViaNative = YES;
        } @catch (__unused NSException *ex) {
            deletedViaNative = NO;
        }
    }

    if (!deletedViaNative && callsToDelete.count > 0) {
        id recentsCtrl = NXSafeKVC(vc, @"recentsController");
        SEL deleteCallsSel = NSSelectorFromString(@"deleteRecentCalls:");
        if (recentsCtrl && [recentsCtrl respondsToSelector:deleteCallsSel]) {
            @try {
                ((void (*)(id, SEL, id))objc_msgSend)(recentsCtrl, deleteCallsSel, callsToDelete);
            } @catch (__unused NSException *ex) {}
        }
    }

    if (uniqueIds.count > 0) {
        [[NXCallHistoryEngine sharedEngine] deleteArchiveRecordsWithUniqueIds:uniqueIds completion:nil];
    }

    [vc setEditing:NO animated:YES];
}

#pragma mark - Single-Finger Gutter Drag Multi-Select

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer != _dragSelectGesture) return YES;
    UIViewController *vc = _vc;
    UITableView *tv = _tableView;
    if (!vc || !tv || !vc.isEditing) return NO;

    CGPoint loc = [gestureRecognizer locationInView:tv];
    if (loc.x > kCheckmarkGutterWidth) return NO;

    CGPoint vel = [_dragSelectGesture velocityInView:tv];
    return fabs(vel.y) >= fabs(vel.x);
}

- (void)applySelection:(BOOL)select forIndexPath:(NSIndexPath *)indexPath {
    UITableView *tv = _tableView;
    if (!tv || !indexPath) return;

    BOOL isSelected = _dragSelectedSet
        ? [_dragSelectedSet containsObject:indexPath]
        : [[tv indexPathsForSelectedRows] containsObject:indexPath];
    if (select && !isSelected) {
        [tv selectRowAtIndexPath:indexPath animated:NO scrollPosition:UITableViewScrollPositionNone];
        [_dragSelectedSet addObject:indexPath];
        [_feedback selectionChanged];
    } else if (!select && isSelected) {
        [tv deselectRowAtIndexPath:indexPath animated:NO];
        [_dragSelectedSet removeObject:indexPath];
        [_feedback selectionChanged];
    }
}

- (void)handleDragSelectPan:(UIPanGestureRecognizer *)pan {
    UITableView *tv = _tableView;
    if (!tv || !_vc.isEditing) return;

    CGPoint loc = [pan locationInView:tv];
    NSIndexPath *currentIP = [tv indexPathForRowAtPoint:loc];

    switch (pan.state) {
        case UIGestureRecognizerStateBegan: {
            if (!currentIP) return;
            _feedback = [[UISelectionFeedbackGenerator alloc] init];
            [_feedback prepare];
            _dragSelectedSet = [NSMutableSet setWithArray:[tv indexPathsForSelectedRows] ?: @[]];
            _dragTotalRows = [self totalSelectableRowCount];
            BOOL alreadySelected = [_dragSelectedSet containsObject:currentIP];
            _dragSelectingMode = !alreadySelected;
            _lastDraggedIndexPath = currentIP;
            [self applySelection:_dragSelectingMode forIndexPath:currentIP];
            [self updateToolbarStateWithSelectedCount:_dragSelectedSet.count totalRows:_dragTotalRows];
            break;
        }
        case UIGestureRecognizerStateChanged: {
            if (!currentIP) return;
            if (!_lastDraggedIndexPath) {
                _lastDraggedIndexPath = currentIP;
                [self applySelection:_dragSelectingMode forIndexPath:currentIP];
            } else if (![currentIP isEqual:_lastDraggedIndexPath]) {
                if (currentIP.section == _lastDraggedIndexPath.section) {
                    NSInteger startRow = MIN(_lastDraggedIndexPath.row, currentIP.row);
                    NSInteger endRow = MAX(_lastDraggedIndexPath.row, currentIP.row);
                    for (NSInteger r = startRow; r <= endRow; r++) {
                        NSIndexPath *ip = [NSIndexPath indexPathForRow:r inSection:currentIP.section];
                        [self applySelection:_dragSelectingMode forIndexPath:ip];
                    }
                } else {
                    [self applySelection:_dragSelectingMode forIndexPath:currentIP];
                }
                _lastDraggedIndexPath = currentIP;
            }
            if (_dragSelectedSet) {
                [self updateToolbarStateWithSelectedCount:_dragSelectedSet.count totalRows:_dragTotalRows];
            } else {
                [self updateToolbarState];
            }
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed: {
            _dragSelectedSet = nil;
            _dragTotalRows = 0;
            _lastDraggedIndexPath = nil;
            _feedback = nil;
            [self updateToolbarState];
            break;
        }
        default:
            break;
    }
}

@end
