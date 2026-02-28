#import "NXRecentsHookCoordinator.h"
#import <Contacts/Contacts.h>
#import <ContactsUI/ContactsUI.h>
#import <objc/runtime.h>
#import "NXCallHistoryEngine.h"
#import "NXCallActionPresenter.h"
#import "NXCallSearchHeaderView.h"
#import "NXCallSearchResultsViewController.h"
#import "NXInlineHistoryCardView.h"
#import "NXRecentsMultiSelectController.h"
#import "NXCallUtils.h"

@interface NSObject (NXRecentsHeaderCompat)
- (id)detailsView;
- (id)recentCall;
- (id)recentsItem;
@end

static const void *kNXSearchHeaderKey = &kNXSearchHeaderKey;
static const void *kNXInlineCardKey = &kNXInlineCardKey;
static const void *kNXInlineRecordsKey = &kNXInlineRecordsKey;
static const void *kNXInlineDidDeleteKey = &kNXInlineDidDeleteKey;
static const void *kNXDetailsDisabledConstraintsKey = &kNXDetailsDisabledConstraintsKey;
static const void *kNXCardBottomConstraintKey = &kNXCardBottomConstraintKey;

static CNContactStore *NXSharedRecentsContactStore(void) {
    static CNContactStore *store = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        store = [[CNContactStore alloc] init];
    });
    return store;
}

static void NXSetInlineCardVisible(UIViewController *vc, NXInlineHistoryCardView *card, UIView *detailsView, BOOL showCard) {
    card.hidden = !showCard;
    detailsView.hidden = showCard;
    NSLayoutConstraint *cardBottom = objc_getAssociatedObject(vc, kNXCardBottomConstraintKey);
    NSArray<NSLayoutConstraint *> *disabled = objc_getAssociatedObject(vc, kNXDetailsDisabledConstraintsKey);
    if (cardBottom) {
        cardBottom.active = showCard;
    }
    for (NSLayoutConstraint *c in disabled) {
        c.active = !showCard;
    }
}

static IMP gOrigDidDeselectIMP = NULL;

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

static void NXSyncHeaderFrame(UITableView *tv, NXCallSearchHeaderView *header) {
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

static void NXUpdateCardEmbeddedAppearance(UIViewController *vc, NXInlineHistoryCardView *card) {
    if (!vc || !card) return;
    card.embeddedInCardCell = NXIsInOpaqueTableCell(vc.view);
}

static void NXHandleInlineCardDeleteTap(UIViewController *vc, UIView *sourceView) {
    if (!vc) return;
    NSArray<NXCallRecord *> *records = objc_getAssociatedObject(vc, kNXInlineRecordsKey);
    UIViewController *presenter = vc.parentViewController ?: vc;
    __weak UIViewController *weakVC = vc;
    NXPresentDeleteAddressPicker(presenter, records, sourceView, ^(__unused NSUInteger deletedCount) {
        UIViewController *strongVC = weakVC;
        if (!strongVC) return;
        objc_setAssociatedObject(strongVC, kNXInlineDidDeleteKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [NXRecentsHookCoordinator refreshInlineHistoryCard:strongVC];
    });
}

static void NXPresentInlineRecordDetail(UIViewController *vc, NXCallRecord *rec, UIView *sourceView) {
    if (!vc || !rec) return;
    UIViewController *presenter = vc.parentViewController ?: vc;
    __weak UIViewController *weakVC = vc;
    [NXCallActionPresenter presentRecordDetailSheetFromViewController:presenter
                                                               record:rec
                                                                title:nil
                                                           sourceView:sourceView
                                                       leadingActions:nil
                                                      trailingActions:nil
                                                            onDeleted:^(__unused NSUInteger deletedCount) {
        UIViewController *strongVC = weakVC;
        if (!strongVC) return;
        objc_setAssociatedObject(strongVC, kNXInlineDidDeleteKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [NXRecentsHookCoordinator refreshInlineHistoryCard:strongVC];
    }];
}

static NXCallRecord *NXSeedRecordFromRecentsHeader(UIViewController *vc) {
    NXCallRecord *seed = [[NXCallRecord alloc] init];
    id recentCall = nil;
    id recentsItem = nil;
    @try {
        if ([vc respondsToSelector:@selector(recentCall)]) {
            recentCall = [vc recentCall];
        }
        if ([vc respondsToSelector:@selector(recentsItem)]) {
            recentsItem = [vc recentsItem];
        }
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
        if (foundContact.identifier.length > 0 &&
            [CNContactStore authorizationStatusForEntityType:CNEntityTypeContacts] == CNAuthorizationStatusAuthorized) {
            CNContactStore *store = NXSharedRecentsContactStore();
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

@implementation NXRecentsHookCoordinator

+ (nullable UITableView *)tableViewForController:(nullable UIViewController *)vc {
    if (!vc) return nil;
    if ([vc isKindOfClass:[UITableViewController class]]) {
        return ((UITableViewController *)vc).tableView;
    }
    if (vc.isViewLoaded) {
        return NXFindTableViewInView(vc.view);
    }
    return nil;
}

+ (void)attachSearchHeaderIfNeeded:(nullable UIViewController *)vc {
    if (!vc || ![vc isKindOfClass:[UIViewController class]]) {
        return;
    }
    UITableView *tv = [self tableViewForController:vc];
    if (!tv) {
        return;
    }

    NXCallSearchHeaderView *existing = objc_getAssociatedObject(vc, kNXSearchHeaderKey);
    if (existing) {
        NXSyncHeaderFrame(tv, existing);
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

    [[NXCallHistoryEngine sharedEngine] reloadIfNeededWithCompletion:nil];
}

+ (void)syncSearchHeaderFrameIfNeeded:(nullable UIViewController *)vc {
    if (!vc) return;
    NXCallSearchHeaderView *header = objc_getAssociatedObject(vc, kNXSearchHeaderKey);
    if (header) {
        NXSyncHeaderFrame([self tableViewForController:vc], header);
    }
}

+ (void)refreshInlineHistoryCard:(nullable UIViewController *)vc {
    if (!vc) return;
    NXInlineHistoryCardView *card = objc_getAssociatedObject(vc, kNXInlineCardKey);
    if (!card) return;

    NXUpdateCardEmbeddedAppearance(vc, card);

    UIView *detailsView = nil;
    @try {
        if ([vc respondsToSelector:@selector(detailsView)]) {
            detailsView = [vc detailsView];
        }
    } @catch (__unused NSException *ex) {}

    NXCallRecord *seed = NXSeedRecordFromRecentsHeader(vc);
    if (seed.contactIdentifier.length == 0 && seed.normalizedDigits.length == 0 && seed.address.length == 0) {
        NXSetInlineCardVisible(vc, card, detailsView, NO);
        NXSyncEnclosingTableHeight(vc, NO);
        return;
    }

    __weak UIViewController *weakVC = vc;
    __weak NXInlineHistoryCardView *weakCard = card;
    [[NXCallHistoryEngine sharedEngine] fetchHistoryForRecord:seed
                                                        scope:NXCallSearchScopeAll
                                                   completion:^(NSArray<NXCallRecord *> *records, NXCallPeerStats *stats) {
        UIViewController *strongVC = weakVC;
        NXInlineHistoryCardView *strongCard = weakCard;
        if (!strongVC || !strongCard) return;

        UIView *strongDetails = nil;
        @try {
            if ([strongVC respondsToSelector:@selector(detailsView)]) {
                strongDetails = [strongVC detailsView];
            }
        } @catch (__unused NSException *ex) {}

        objc_setAssociatedObject(strongVC, kNXInlineRecordsKey, records ?: @[], OBJC_ASSOCIATION_COPY_NONATOMIC);

        if (records.count == 0) {
            BOOL didDelete = [objc_getAssociatedObject(strongVC, kNXInlineDidDeleteKey) boolValue];
            if (didDelete) {
                NXSetInlineCardVisible(strongVC, strongCard, strongDetails, YES);
                [strongCard updateWithRecords:@[] stats:stats];
            } else {
                NXSetInlineCardVisible(strongVC, strongCard, strongDetails, NO);
                NXSyncEnclosingTableHeight(strongVC, NO);
            }
            return;
        }

        NXSetInlineCardVisible(strongVC, strongCard, strongDetails, YES);
        NXUpdateCardEmbeddedAppearance(strongVC, strongCard);
        [strongCard updateWithRecords:records stats:stats];
    }];
}

+ (void)attachInlineHistoryCardIfNeeded:(nullable UIViewController *)vc {
    if (!vc || !vc.isViewLoaded) return;
    UIView *detailsView = nil;
    @try {
        if ([vc respondsToSelector:@selector(detailsView)]) {
            detailsView = [vc detailsView];
        }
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

    __weak UIViewController *weakVC = vc;
    card.onHeightChanged = ^(BOOL animated) {
        UIViewController *strongVC = weakVC;
        if (!strongVC) return;
        NXSyncEnclosingTableHeight(strongVC, animated);
    };
    card.onSelectRecord = ^(NXCallRecord *record, UIView *sourceView) {
        UIViewController *strongVC = weakVC;
        if (!strongVC) return;
        NXPresentInlineRecordDetail(strongVC, record, sourceView);
    };
    card.onDeleteTapped = ^(UIView *sourceView) {
        UIViewController *strongVC = weakVC;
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
        objc_setAssociatedObject(vc, kNXDetailsDisabledConstraintsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(vc, kNXCardBottomConstraintKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        detailsView.hidden = YES;
    } else if (container) {
        NSMutableArray<NSLayoutConstraint *> *disabledConstraints = [NSMutableArray array];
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
                        [disabledConstraints addObject:c];
                    }
                }
            }
        }

        [container addSubview:card];
        NSLayoutConstraint *cardBottom = [card.bottomAnchor constraintEqualToAnchor:container.bottomAnchor];
        [NSLayoutConstraint activateConstraints:@[
            [card.topAnchor constraintEqualToAnchor:detailsView.topAnchor],
            [card.leadingAnchor constraintEqualToAnchor:detailsView.leadingAnchor],
            [card.trailingAnchor constraintEqualToAnchor:detailsView.trailingAnchor],
            cardBottom
        ]];
        objc_setAssociatedObject(vc, kNXDetailsDisabledConstraintsKey, [disabledConstraints copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(vc, kNXCardBottomConstraintKey, cardBottom, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        detailsView.hidden = YES;
    } else {
        return;
    }

    objc_setAssociatedObject(vc, kNXInlineCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

+ (void)syncInlineCardAppearanceAndHeight:(nullable UIViewController *)vc {
    if (!vc) return;
    NXInlineHistoryCardView *card = objc_getAssociatedObject(vc, kNXInlineCardKey);
    if (card) {
        NXUpdateCardEmbeddedAppearance(vc, card);
        NXSyncEnclosingTableHeight(vc, NO);
    }
}

+ (void)installRecentsMultiSelectDelegatesOnClass:(nullable Class)cls {
    if (!cls) return;

    SEL deselectSel = @selector(tableView:didDeselectRowAtIndexPath:);
    if (class_addMethod(cls, deselectSel, (IMP)NXRecentsDidDeselectRow, "v@:@@")) {
        Class superCls = class_getSuperclass(cls);
        Method superDeselect = superCls ? class_getInstanceMethod(superCls, deselectSel) : NULL;
        if (superDeselect) {
            gOrigDidDeselectIMP = method_getImplementation(superDeselect);
        }
    } else {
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

@end
