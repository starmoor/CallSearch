#import <UIKit/UIKit.h>
#import <Contacts/Contacts.h>
#import <ContactsUI/ContactsUI.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "NXCallHistoryEngine.h"
#import "NXCallActionPresenter.h"
#import "NXCallSearchHeaderView.h"
#import "NXCallSearchResultsViewController.h"
#import "NXInlineHistoryCardView.h"
#import "NXRecentsMultiSelectController.h"
#import "NXCallUtils.h"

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

static void NXUpdateCardEmbeddedAppearance(UIViewController *vc, NXInlineHistoryCardView *card) {
    if (!vc || !card) return;
    card.embeddedInCardCell = NXIsInOpaqueTableCell(vc.view);
}

static void NXRefreshInlineHistoryCard(MPRecentsContactHeaderViewController *vc);

static void NXHandleInlineCardDeleteTap(MPRecentsContactHeaderViewController *vc, UIView *sourceView) {
    if (!vc) return;
    NSArray<NXCallRecord *> *records = objc_getAssociatedObject(vc, kNXInlineRecordsKey);
    UIViewController *presenter = vc.parentViewController ?: vc;
    __weak MPRecentsContactHeaderViewController *weakVC = vc;
    NXPresentDeleteAddressPicker(presenter, records, sourceView, ^(__unused NSUInteger deletedCount) {
        MPRecentsContactHeaderViewController *strongVC = weakVC;
        if (!strongVC) return;
        objc_setAssociatedObject(strongVC, kNXInlineDidDeleteKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NXRefreshInlineHistoryCard(strongVC);
    });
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
        seed.displayName = seed.address.length > 0 ? seed.address : NXUnknownNumberTitle();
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

#pragma mark - Recents Multi-Select Delegate Injection

static IMP gOrigDidDeselectIMP = NULL;

static void NXRecentsDidDeselectRow(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    if ([self isKindOfClass:[UIViewController class]] && ((UIViewController *)self).isEditing) {
        [[NXRecentsMultiSelectController controllerForRecentsViewController:(UIViewController *)self] handleSelectionChanged];
        return;
    }
    if (gOrigDidDeselectIMP) {
        ((void (*)(id, SEL, UITableView *, NSIndexPath *))gOrigDidDeselectIMP)(self, _cmd, tableView, indexPath);
    }
}

static BOOL NXRecentsShouldBeginMultiSelect(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    return YES;
}

static void NXRecentsDidBeginMultiSelect(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    if (![self isKindOfClass:[UIViewController class]]) return;
    UIViewController *vc = (UIViewController *)self;
    if (!vc.isEditing) {
        [vc setEditing:YES animated:YES];
    }
    [[NXRecentsMultiSelectController controllerForRecentsViewController:vc] handleSelectionChanged];
}

static void NXRecentsDidEndMultiSelect(id self, SEL _cmd, UITableView *tableView) {
    if (![self isKindOfClass:[UIViewController class]]) return;
    [[NXRecentsMultiSelectController controllerForRecentsViewController:(UIViewController *)self] handleSelectionChanged];
}

static void NXInstallRecentsMultiSelectDelegates(Class cls) {
    if (!cls) return;

    SEL deselectSel = @selector(tableView:didDeselectRowAtIndexPath:);
    if (!class_addMethod(cls, deselectSel, (IMP)NXRecentsDidDeselectRow, "v@:@@")) {
        Method origDeselect = class_getInstanceMethod(cls, deselectSel);
        if (origDeselect) {
            gOrigDidDeselectIMP = method_setImplementation(origDeselect, (IMP)NXRecentsDidDeselectRow);
        }
    }

    SEL shouldBeginSel = @selector(tableView:shouldBeginMultipleSelectionInteractionAtIndexPath:);
    if (!class_addMethod(cls, shouldBeginSel, (IMP)NXRecentsShouldBeginMultiSelect, "B@:@@")) {
        Method m = class_getInstanceMethod(cls, shouldBeginSel);
        if (m) method_setImplementation(m, (IMP)NXRecentsShouldBeginMultiSelect);
    }

    SEL didBeginSel = @selector(tableView:didBeginMultipleSelectionInteractionAtIndexPath:);
    if (!class_addMethod(cls, didBeginSel, (IMP)NXRecentsDidBeginMultiSelect, "v@:@@")) {
        Method m = class_getInstanceMethod(cls, didBeginSel);
        if (m) method_setImplementation(m, (IMP)NXRecentsDidBeginMultiSelect);
    }

    SEL didEndSel = @selector(tableViewDidEndMultipleSelectionInteraction:);
    if (!class_addMethod(cls, didEndSel, (IMP)NXRecentsDidEndMultiSelect, "v@:@")) {
        Method m = class_getInstanceMethod(cls, didEndSel);
        if (m) method_setImplementation(m, (IMP)NXRecentsDidEndMultiSelect);
    }
}

%group MPRecentsHook

%hook MPRecentsTableViewController

- (void)viewDidLoad {
    %orig;
    NXAttachSearchHeaderIfNeeded(self);
    [[NXRecentsMultiSelectController controllerForRecentsViewController:self] attachToTableViewIfNeeded:NXTableViewForController(self)];
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    NXAttachSearchHeaderIfNeeded(self);
    [[NXCallHistoryEngine sharedEngine] reloadIfNeededWithCompletion:nil];
    NXRecentsMultiSelectController *multi = [NXRecentsMultiSelectController controllerForRecentsViewController:self];
    [multi attachToTableViewIfNeeded:NXTableViewForController(self)];
    [multi handleViewWillAppear];
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    [[NXRecentsMultiSelectController controllerForRecentsViewController:self] handleViewWillDisappear];
}

- (void)viewDidLayoutSubviews {
    %orig;
    NXCallSearchHeaderView *header = objc_getAssociatedObject(self, kNXSearchHeaderKey);
    if (header) {
        NXSyncHeaderFrameIfNeeded(NXTableViewForController(self), header);
    }
}

- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    UITableView *tv = NXTableViewForController(self);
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
        Class recentsCls = objc_getClass("MPRecentsTableViewController");
        if (recentsCls != Nil) {
            NXInstallRecentsMultiSelectDelegates(recentsCls);
            %init(MPRecentsHook);
        }
        if (objc_getClass("MPRecentsContactHeaderViewController") != Nil) {
            %init(MPRecentsHeaderHook);
        }
        %init(NavFallbackHook);
    }
}
