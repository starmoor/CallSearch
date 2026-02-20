#import <UIKit/UIKit.h>
#import <Contacts/Contacts.h>
#import <ContactsUI/ContactsUI.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "NXCallHistoryEngine.h"
#import "NXCallActionPresenter.h"
#import "NXCallSearchResultsViewController.h"
#import "NXInlineHistoryCardView.h"

@interface MPRecentsTableViewController : UITableViewController
@end

@interface MPRecentsContactHeaderViewController : UIViewController
@property (nonatomic, strong) UIView *detailsView;
@property (nonatomic, strong) id recentCall;
@property (nonatomic, strong) id recentsItem;
@end

static const void *kNXSearchHeaderKey = &kNXSearchHeaderKey;
static const void *kNXInlineCardKey = &kNXInlineCardKey;
static const void *kNXInlineRecordsKey = &kNXInlineRecordsKey;
static const void *kNXInlineDidDeleteKey = &kNXInlineDidDeleteKey;

static UITableView *NXFindTableViewInView(UIView *view) {
    if ([view isKindOfClass:[UITableView class]]) {
        return (UITableView *)view;
    }
    for (UIView *sub in view.subviews) {
        UITableView *found = NXFindTableViewInView(sub);
        if (found) return found;
    }
    return nil;
}

static UITableView *NXTableViewForController(UIViewController *vc) {
    if (!vc) return nil;
    if ([vc isKindOfClass:[UITableViewController class]]) {
        return ((UITableViewController *)vc).tableView;
    }
    if (vc.isViewLoaded) {
        return NXFindTableViewInView(vc.view);
    }
    return nil;
}

static void NXSyncHeaderFrameIfNeeded(UITableView *tv, NXCallSearchHeaderView *header) {
    if (!tv || !header) return;
    CGFloat targetW = tv.bounds.size.width > 0 ? tv.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    CGRect f = header.frame;
    if (fabs(f.size.width - targetW) > 0.5 || fabs(f.size.height - 48.0) > 0.5) {
        header.frame = CGRectMake(0, 0, targetW, 48.0);
        if (tv.tableHeaderView == header) {
            tv.tableHeaderView = header;
        }
    }
}

static void NXAttachSearchHeaderIfNeeded(UIViewController *vc) {
    if (!vc || ![vc isKindOfClass:[UIViewController class]]) {
        return;
    }
    UITableView *tv = NXTableViewForController(vc);
    if (!tv) {
        return;
    }

    NXCallSearchHeaderView *existing = objc_getAssociatedObject(vc, kNXSearchHeaderKey);
    if (existing) {
        NXSyncHeaderFrameIfNeeded(tv, existing);
        if (tv.tableHeaderView != existing) {
            tv.tableHeaderView = existing;
        }
        return;
    }

    CGFloat width = tv.bounds.size.width > 0 ? tv.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    NXCallSearchHeaderView *header = [[NXCallSearchHeaderView alloc] initWithFrame:CGRectMake(0, 0, width, 48.0)];
    __weak UIViewController *weakVC = vc;
    header.onTap = ^{
        UIViewController *strongVC = weakVC;
        if (!strongVC) return;
        NXCallSearchResultsViewController *resultsVC = [[NXCallSearchResultsViewController alloc] init];
        [strongVC presentViewController:resultsVC animated:YES completion:nil];
    };

    objc_setAssociatedObject(vc, kNXSearchHeaderKey, header, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    tv.tableHeaderView = header;

    // Pre-warm full call history index in background
    [[NXCallHistoryEngine sharedEngine] reloadIfNeededWithCompletion:nil];
}

#pragma mark - Native Recents (i) Inline Expandable History Card

static id NXSafeKVC(id obj, NSString *key) {
    if (!obj || key.length == 0) return nil;
    @try {
        return [obj valueForKey:key];
    } @catch (__unused NSException *ex) {
        return nil;
    }
}

static BOOL NXColorIsOpaqueish(UIColor *color) {
    if (!color || color == [UIColor clearColor]) return NO;
    CGFloat alpha = 0.0;
    if ([color getWhite:nil alpha:&alpha]) {
        return alpha > 0.05;
    }
    if ([color getRed:nil green:nil blue:nil alpha:&alpha]) {
        return alpha > 0.05;
    }
    return CGColorGetAlpha(color.CGColor) > 0.05;
}

static void NXUpdateCardEmbeddedAppearance(UIViewController *vc, NXInlineHistoryCardView *card) {
    if (!vc || !card) return;
    UIView *cursor = vc.view.superview;
    BOOL inOpaqueCell = NO;
    while (cursor) {
        if ([cursor isKindOfClass:[UITableViewCell class]]) {
            UITableViewCell *cell = (UITableViewCell *)cursor;
            if (NXColorIsOpaqueish(cell.backgroundColor) ||
                NXColorIsOpaqueish(cell.contentView.backgroundColor) ||
                (cell.backgroundView != nil && NXColorIsOpaqueish(cell.backgroundView.backgroundColor))) {
                inOpaqueCell = YES;
            } else if (@available(iOS 14.0, *)) {
                UIBackgroundConfiguration *cfg = cell.backgroundConfiguration;
                if (cfg && NXColorIsOpaqueish(cfg.backgroundColor)) {
                    inOpaqueCell = YES;
                }
            }
            break;
        }
        cursor = cursor.superview;
    }
    card.embeddedInCardCell = inOpaqueCell;
}

static void NXSyncEnclosingTableHeight(UIViewController *vc, BOOL animated) {
    if (!vc || !vc.isViewLoaded) return;

    [vc.view setNeedsLayout];
    [vc.view layoutIfNeeded];

    CGFloat w = vc.view.bounds.size.width;
    if (w > 1.0) {
        CGSize fit = [vc.view systemLayoutSizeFittingSize:CGSizeMake(w, UILayoutFittingCompressedSize.height)
                            withHorizontalFittingPriority:UILayoutPriorityRequired
                                  verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
        if (fit.height > 1.0 && fabs(vc.preferredContentSize.height - fit.height) > 0.5) {
            vc.preferredContentSize = CGSizeMake(w, fit.height);
        }
    }

    UITableViewCell *enclosingCell = nil;
    UITableView *enclosingTable = nil;
    UIView *cursor = vc.view.superview;
    while (cursor) {
        if (!enclosingCell && [cursor isKindOfClass:[UITableViewCell class]]) {
            enclosingCell = (UITableViewCell *)cursor;
        }
        if ([cursor isKindOfClass:[UITableView class]]) {
            enclosingTable = (UITableView *)cursor;
            break;
        }
        cursor = cursor.superview;
    }

    if (!enclosingTable || enclosingTable.window == nil) return;

    if (enclosingCell) {
        if (animated) {
            [enclosingTable beginUpdates];
            [enclosingTable endUpdates];
        } else {
            [UIView performWithoutAnimation:^{
                [enclosingTable beginUpdates];
                [enclosingTable endUpdates];
            }];
        }
    } else if (enclosingTable.tableHeaderView && [vc.view isDescendantOfView:enclosingTable.tableHeaderView]) {
        UIView *header = enclosingTable.tableHeaderView;
        CGFloat tw = enclosingTable.bounds.size.width;
        if (tw > 1.0) {
            CGSize target = [header systemLayoutSizeFittingSize:CGSizeMake(tw, UILayoutFittingCompressedSize.height)
                                  withHorizontalFittingPriority:UILayoutPriorityRequired
                                        verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
            if (target.height > 1.0 && fabs(header.frame.size.height - target.height) > 0.5) {
                void (^applyHeader)(void) = ^{
                    CGRect f = header.frame;
                    f.size.height = target.height;
                    header.frame = f;
                    enclosingTable.tableHeaderView = header;
                };
                if (animated) {
                    [UIView animateWithDuration:0.22 animations:applyHeader];
                } else {
                    applyHeader();
                }
            }
        }
    }
}

static void NXRefreshInlineHistoryCard(MPRecentsContactHeaderViewController *vc);

static void NXConfirmDeleteAddressFromHeader(MPRecentsContactHeaderViewController *vc, NSString *address) {
    if (!vc || address.length == 0) return;
    UIViewController *presenter = vc.parentViewController ?: vc;
    __weak MPRecentsContactHeaderViewController *weakVC = vc;
    [NXCallActionPresenter presentDeleteConfirmationFromViewController:presenter
                                                               address:address
                                                             onDeleted:^(__unused NSUInteger deletedCount) {
        MPRecentsContactHeaderViewController *strongVC = weakVC;
        if (!strongVC) return;
        objc_setAssociatedObject(strongVC, kNXInlineDidDeleteKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NXRefreshInlineHistoryCard(strongVC);
    }];
}

static void NXHandleInlineCardDeleteTap(MPRecentsContactHeaderViewController *vc, UIView *sourceView) {
    if (!vc) return;
    NSArray<NXCallRecord *> *records = objc_getAssociatedObject(vc, kNXInlineRecordsKey);
    NSMutableOrderedSet<NSString *> *seenKeys = [NSMutableOrderedSet orderedSet];
    NSMutableArray<NSString *> *uniqueAddresses = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSNumber *> *countsByKey = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *displayAddrByKey = [NSMutableDictionary dictionary];

    for (NXCallRecord *rec in records) {
        if (rec.address.length == 0) continue;
        NSString *digits = [NXCallRecord normalizeDigits:rec.address];
        NSString *key = digits.length > 0 ? ([NXCallRecord stripChinaPrefix:digits] ?: digits) : rec.address.lowercaseString;
        if (key.length == 0) key = rec.address;
        countsByKey[key] = @(countsByKey[key].unsignedIntegerValue + 1);
        if (![seenKeys containsObject:key]) {
            [seenKeys addObject:key];
            [uniqueAddresses addObject:rec.address];
            displayAddrByKey[key] = rec.address;
        }
    }

    if (uniqueAddresses.count == 0) return;

    if (uniqueAddresses.count == 1) {
        NXConfirmDeleteAddressFromHeader(vc, uniqueAddresses.firstObject);
        return;
    }

    UIAlertController *picker = [UIAlertController alertControllerWithTitle:@"选择要清空通话记录的号码"
                                                                    message:nil
                                                             preferredStyle:UIAlertControllerStyleActionSheet];
    __weak MPRecentsContactHeaderViewController *weakVC = vc;
    for (NSString *key in seenKeys) {
        NSString *addr = displayAddrByKey[key];
        NSUInteger cnt = countsByKey[key].unsignedIntegerValue;
        NSString *title = [NSString stringWithFormat:@"%@（%lu 条）", addr, (unsigned long)cnt];
        [picker addAction:[UIAlertAction actionWithTitle:title
                                                   style:UIAlertActionStyleDestructive
                                                 handler:^(__unused UIAlertAction *action) {
            MPRecentsContactHeaderViewController *strongVC = weakVC;
            if (strongVC) {
                NXConfirmDeleteAddressFromHeader(strongVC, addr);
            }
        }]];
    }
    [picker addAction:[UIAlertAction actionWithTitle:@"取消"
                                               style:UIAlertActionStyleCancel
                                             handler:nil]];

    if (picker.popoverPresentationController && sourceView) {
        picker.popoverPresentationController.sourceView = sourceView;
        picker.popoverPresentationController.sourceRect = sourceView.bounds;
    }

    UIViewController *presenter = vc.parentViewController ?: vc;
    [presenter presentViewController:picker animated:YES completion:nil];
}

static void NXPresentInlineRecordDetail(MPRecentsContactHeaderViewController *vc, NXCallRecord *rec, UIView *sourceView) {
    if (!vc || !rec) return;
    UIViewController *presenter = vc.parentViewController ?: vc;
    __weak MPRecentsContactHeaderViewController *weakVC = vc;
    [NXCallActionPresenter presentRecordDetailSheetFromViewController:presenter
                                                               record:rec
                                                                title:nil
                                                           sourceView:sourceView
                                                       leadingActions:nil
                                                      trailingActions:nil
                                                            onDeleted:^(__unused NSUInteger deletedCount) {
        MPRecentsContactHeaderViewController *strongVC = weakVC;
        if (!strongVC) return;
        objc_setAssociatedObject(strongVC, kNXInlineDidDeleteKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NXRefreshInlineHistoryCard(strongVC);
    }];
}

static NXCallRecord *NXSeedRecordFromRecentsHeader(MPRecentsContactHeaderViewController *vc) {
    NXCallRecord *seed = [[NXCallRecord alloc] init];
    id recentCall = nil;
    id recentsItem = nil;
    @try {
        recentCall = [vc recentCall];
        recentsItem = [vc recentsItem];
    } @catch (__unused NSException *ex) {}

    if (recentCall) {
        id callerId = NXSafeKVC(recentCall, @"callerId");
        if ([callerId isKindOfClass:[NSString class]] && [(NSString *)callerId length] > 0) {
            seed.address = callerId;
        } else {
            id handles = NXSafeKVC(recentCall, @"remoteParticipantHandles");
            if ([handles conformsToProtocol:@protocol(NSFastEnumeration)]) {
                for (id handle in handles) {
                    id hVal = NXSafeKVC(handle, @"value");
                    if ([hVal isKindOfClass:[NSString class]] && [(NSString *)hVal length] > 0) {
                        seed.address = hVal;
                        break;
                    }
                }
            }
        }
        id loc = NXSafeKVC(recentCall, @"callerIdLocation");
        if ([loc isKindOfClass:[NSString class]]) seed.location = loc;
        id sp = NXSafeKVC(recentCall, @"serviceProvider");
        if ([sp isKindOfClass:[NSString class]]) seed.serviceProvider = sp;
        id dt = NXSafeKVC(recentCall, @"date");
        if ([dt isKindOfClass:[NSDate class]]) seed.date = dt;
        id uid = NXSafeKVC(recentCall, @"uniqueId");
        if ([uid isKindOfClass:[NSString class]]) seed.uniqueId = uid;

        id name = NXSafeKVC(recentCall, @"name") ?: NXSafeKVC(recentCall, @"callerName");
        if ([name isKindOfClass:[NSString class]] && [(NSString *)name length] > 0) {
            seed.displayName = name;
        }
    }

    if (seed.displayName.length == 0 && recentsItem) {
        id locTitle = NXSafeKVC(recentsItem, @"localizedTitle");
        if ([locTitle isKindOfClass:[NSString class]] && [(NSString *)locTitle length] > 0) {
            seed.displayName = locTitle;
        }
    }

    // Check parent view controllers (up to 4 levels) for CNContactViewController
    CNContact *foundContact = nil;
    UIViewController *cursor = vc.parentViewController;
    for (int depth = 0; depth < 4 && cursor != nil; depth++) {
        if ([cursor isKindOfClass:[CNContactViewController class]]) {
            foundContact = ((CNContactViewController *)cursor).contact;
            break;
        }
        if ([cursor respondsToSelector:@selector(contact)]) {
            id maybeContact = [cursor performSelector:@selector(contact)];
            if ([maybeContact isKindOfClass:[CNContact class]]) {
                foundContact = (CNContact *)maybeContact;
                break;
            }
        }
        cursor = cursor.parentViewController;
    }

    if (foundContact) {
        // Verify contact actually exists in CNContactStore (unknown callers create transient identifiers)
        if (foundContact.identifier.length > 0 &&
            [CNContactStore authorizationStatusForEntityType:CNEntityTypeContacts] == CNAuthorizationStatusAuthorized) {
            CNContactStore *store = [[CNContactStore alloc] init];
            NSArray<id<CNKeyDescriptor>> *keys = @[
                CNContactIdentifierKey,
                [CNContactFormatter descriptorForRequiredKeysForStyle:CNContactFormatterStyleFullName],
                CNContactPhoneNumbersKey
            ];
            NSError *err = nil;
            CNContact *stored = [store unifiedContactWithIdentifier:foundContact.identifier keysToFetch:keys error:&err];
            if (stored && stored.identifier.length > 0) {
                seed.contactIdentifier = stored.identifier;
                if (seed.displayName.length == 0) {
                    NSString *formatted = [CNContactFormatter stringFromContact:stored style:CNContactFormatterStyleFullName];
                    if (formatted.length > 0) {
                        seed.displayName = formatted;
                    }
                }
                if (seed.address.length == 0 && stored.phoneNumbers.count > 0) {
                    seed.address = stored.phoneNumbers.firstObject.value.stringValue;
                }
            }
        }
        if (seed.address.length == 0 && [foundContact isKeyAvailable:CNContactPhoneNumbersKey] && foundContact.phoneNumbers.count > 0) {
            seed.address = foundContact.phoneNumbers.firstObject.value.stringValue;
        }
    }

    seed.normalizedDigits = [NXCallRecord normalizeDigits:seed.address];
    if (seed.displayName.length == 0) {
        seed.displayName = seed.address.length > 0 ? seed.address : @"未知号码";
    }
    return seed;
}

static void NXRefreshInlineHistoryCard(MPRecentsContactHeaderViewController *vc) {
    NXInlineHistoryCardView *card = objc_getAssociatedObject(vc, kNXInlineCardKey);
    if (!card) return;

    NXUpdateCardEmbeddedAppearance(vc, card);

    NXCallRecord *seed = NXSeedRecordFromRecentsHeader(vc);
    if (seed.contactIdentifier.length == 0 && seed.normalizedDigits.length == 0 && seed.address.length == 0) {
        card.hidden = YES;
        @try { vc.detailsView.hidden = NO; } @catch (__unused NSException *ex) {}
        NXSyncEnclosingTableHeight(vc, NO);
        return;
    }

    __weak MPRecentsContactHeaderViewController *weakVC = vc;
    __weak NXInlineHistoryCardView *weakCard = card;
    [[NXCallHistoryEngine sharedEngine] fetchHistoryForRecord:seed
                                                        scope:NXCallSearchScopeAll
                                                   completion:^(NSArray<NXCallRecord *> *records, NXCallPeerStats *stats) {
        MPRecentsContactHeaderViewController *strongVC = weakVC;
        NXInlineHistoryCardView *strongCard = weakCard;
        if (!strongVC || !strongCard) return;

        objc_setAssociatedObject(strongVC, kNXInlineRecordsKey, records ?: @[], OBJC_ASSOCIATION_COPY_NONATOMIC);

        if (records.count == 0) {
            BOOL didDelete = [objc_getAssociatedObject(strongVC, kNXInlineDidDeleteKey) boolValue];
            if (didDelete) {
                @try { strongVC.detailsView.hidden = YES; } @catch (__unused NSException *ex) {}
                strongCard.hidden = NO;
                [strongCard updateWithRecords:@[] stats:stats];
            } else {
                strongCard.hidden = YES;
                @try { strongVC.detailsView.hidden = NO; } @catch (__unused NSException *ex) {}
                NXSyncEnclosingTableHeight(strongVC, NO);
            }
            return;
        }

        @try { strongVC.detailsView.hidden = YES; } @catch (__unused NSException *ex) {}
        strongCard.hidden = NO;
        NXUpdateCardEmbeddedAppearance(strongVC, strongCard);
        [strongCard updateWithRecords:records stats:stats];
    }];
}

static void NXAttachInlineHistoryCardIfNeeded(MPRecentsContactHeaderViewController *vc) {
    if (!vc || !vc.isViewLoaded) return;
    UIView *detailsView = nil;
    @try {
        detailsView = [vc detailsView];
    } @catch (__unused NSException *ex) {
        detailsView = nil;
    }
    if (!detailsView || ![detailsView isDescendantOfView:vc.view]) return;

    NXInlineHistoryCardView *existing = objc_getAssociatedObject(vc, kNXInlineCardKey);
    if (existing) {
        if (existing.superview != nil) {
            NXUpdateCardEmbeddedAppearance(vc, existing);
            return;
        }
        objc_setAssociatedObject(vc, kNXInlineCardKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    NXInlineHistoryCardView *card = [[NXInlineHistoryCardView alloc] initWithFrame:CGRectZero];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [card showLoading];

    __weak MPRecentsContactHeaderViewController *weakVC = vc;
    card.onHeightChanged = ^(BOOL animated) {
        MPRecentsContactHeaderViewController *strongVC = weakVC;
        if (!strongVC) return;
        NXSyncEnclosingTableHeight(strongVC, animated);
    };
    card.onSelectRecord = ^(NXCallRecord *record, UIView *sourceView) {
        MPRecentsContactHeaderViewController *strongVC = weakVC;
        if (!strongVC) return;
        NXPresentInlineRecordDetail(strongVC, record, sourceView);
    };
    card.onDeleteTapped = ^(UIView *sourceView) {
        MPRecentsContactHeaderViewController *strongVC = weakVC;
        if (!strongVC) return;
        NXHandleInlineCardDeleteTap(strongVC, sourceView);
    };

    UIView *container = detailsView.superview;
    if ([container isKindOfClass:[UIStackView class]]) {
        UIStackView *stack = (UIStackView *)container;
        NSUInteger idx = [stack.arrangedSubviews indexOfObject:detailsView];
        if (idx != NSNotFound) {
            [stack insertArrangedSubview:card atIndex:idx];
        } else {
            [stack addArrangedSubview:card];
        }
        detailsView.hidden = YES;
    } else if (container) {
        // Deactivate constraints tying detailsView to container's bottom so card drives height
        NSArray<UIView *> *constraintOwners = (container == vc.view) ? @[vc.view] : @[container, vc.view];
        for (UIView *owner in constraintOwners) {
            for (NSLayoutConstraint *c in owner.constraints) {
                BOOL involvesDetailsBottom =
                    (c.firstItem == detailsView && (c.firstAttribute == NSLayoutAttributeBottom || c.firstAttribute == NSLayoutAttributeLastBaseline)) ||
                    (c.secondItem == detailsView && (c.secondAttribute == NSLayoutAttributeBottom || c.secondAttribute == NSLayoutAttributeLastBaseline));
                if (involvesDetailsBottom) {
                    id other = (c.firstItem == detailsView) ? c.secondItem : c.firstItem;
                    if (other == container || other == vc.view || other == vc.view.safeAreaLayoutGuide || other == container.safeAreaLayoutGuide) {
                        c.active = NO;
                    }
                }
            }
        }

        [container addSubview:card];
        [NSLayoutConstraint activateConstraints:@[
            [card.topAnchor constraintEqualToAnchor:detailsView.topAnchor],
            [card.leadingAnchor constraintEqualToAnchor:detailsView.leadingAnchor],
            [card.trailingAnchor constraintEqualToAnchor:detailsView.trailingAnchor],
            [card.bottomAnchor constraintEqualToAnchor:container.bottomAnchor]
        ]];
        detailsView.hidden = YES;
    } else {
        return;
    }

    objc_setAssociatedObject(vc, kNXInlineCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NXRefreshInlineHistoryCard(vc);
}

%group MPRecentsHook

%hook MPRecentsTableViewController

- (void)viewDidLoad {
    %orig;
    NXAttachSearchHeaderIfNeeded(self);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    NXAttachSearchHeaderIfNeeded(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    NXCallSearchHeaderView *header = objc_getAssociatedObject(self, kNXSearchHeaderKey);
    if (header) {
        NXSyncHeaderFrameIfNeeded(NXTableViewForController(self), header);
    }
}

%end

%end

%group MPRecentsHeaderHook

%hook MPRecentsContactHeaderViewController

- (void)viewDidLoad {
    %orig;
    NXAttachInlineHistoryCardIfNeeded(self);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    NXAttachInlineHistoryCardIfNeeded(self);
    NXRefreshInlineHistoryCard(self);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    NXInlineHistoryCardView *card = objc_getAssociatedObject(self, kNXInlineCardKey);
    if (card) {
        NXUpdateCardEmbeddedAppearance(self, card);
        NXSyncEnclosingTableHeight(self, NO);
    }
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
            NXAttachSearchHeaderIfNeeded(topVC);
        }
    }
}

%end

%end

%ctor {
    @autoreleasepool {
        if (objc_getClass("MPRecentsTableViewController") != Nil) {
            %init(MPRecentsHook);
        }
        if (objc_getClass("MPRecentsContactHeaderViewController") != Nil) {
            %init(MPRecentsHeaderHook);
        }
        %init(NavFallbackHook);
    }
}
