#import "NXCallUtils.h"
#import "NXCallRecord.h"
#import "NXCallActionPresenter.h"
#import <QuartzCore/QuartzCore.h>
#import <time.h>

BOOL NXIsChineseLocale(void) {
    static BOOL isZh = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *lang = [NSLocale preferredLanguages].firstObject.lowercaseString ?: @"";
        isZh = [lang hasPrefix:@"zh"];
    });
    return isZh;
}

BOOL NXIsRussianLocale(void) {
    static BOOL isRu = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *lang = [NSLocale preferredLanguages].firstObject.lowercaseString ?: @"";
        isRu = [lang hasPrefix:@"ru"];
    });
    return isRu;
}

NSString *NXLoc(NSString *zh, NSString *en) {
    return NXIsChineseLocale() ? zh : en;
}

NSString *NXLoc3(NSString *zh, NSString *en, NSString *ru) {
    if (NXIsChineseLocale()) return zh;
    if (NXIsRussianLocale()) return ru;
    return en;
}

NSString *NXUnknownNumberTitle(void) {
    return NXLoc(@"未知号码", @"Unknown");
}

id _Nullable NXSafeKVC(id _Nullable obj, NSString *key) {
    if (!obj || key.length == 0) return nil;
    @try {
        return [obj valueForKey:key];
    } @catch (__unused NSException *ex) {
        return nil;
    }
}

NSString *NXFormatRelativeCallDate(NSDate * _Nullable date, BOOL compact) {
    if (!date) {
        return compact ? NXLoc(@"未知时间", @"Unknown") : @"";
    }

    time_t targetTs = (time_t)floor(date.timeIntervalSince1970);
    time_t nowTs = time(NULL);
    struct tm targetTM;
    struct tm nowTM;
    if (localtime_r(&targetTs, &targetTM) == NULL || localtime_r(&nowTs, &nowTM) == NULL) {
        return @"";
    }

    if (targetTM.tm_year == nowTM.tm_year && targetTM.tm_yday == nowTM.tm_yday) {
        return [NSString stringWithFormat:NXLoc(@"今天 %02d:%02d", @"Today %02d:%02d"),
                targetTM.tm_hour, targetTM.tm_min];
    }

    struct tm yestTM = nowTM;
    yestTM.tm_mday -= 1;
    yestTM.tm_isdst = -1;
    if (mktime(&yestTM) != (time_t)-1 &&
        targetTM.tm_year == yestTM.tm_year && targetTM.tm_yday == yestTM.tm_yday) {
        return [NSString stringWithFormat:NXLoc(@"昨天 %02d:%02d", @"Yesterday %02d:%02d"),
                targetTM.tm_hour, targetTM.tm_min];
    }

    int mon = targetTM.tm_mon + 1;
    int day = targetTM.tm_mday;
    if (targetTM.tm_year == nowTM.tm_year) {
        return compact
            ? [NSString stringWithFormat:@"%02d-%02d %02d:%02d", mon, day, targetTM.tm_hour, targetTM.tm_min]
            : [NSString stringWithFormat:@"%02d/%02d %02d:%02d", mon, day, targetTM.tm_hour, targetTM.tm_min];
    }

    int fullYear = targetTM.tm_year + 1900;
    return compact
        ? [NSString stringWithFormat:@"%02d/%02d/%02d %02d:%02d", fullYear % 100, mon, day, targetTM.tm_hour, targetTM.tm_min]
        : [NSString stringWithFormat:@"%04d/%02d/%02d %02d:%02d", fullYear, mon, day, targetTM.tm_hour, targetTM.tm_min];
}

UILabel *NXMakeSIMBadgeLabel(void) {
    UILabel *label = [[UILabel alloc] init];
    label.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightSemibold];
    label.textColor = [UIColor secondaryLabelColor];
    label.backgroundColor = [UIColor tertiarySystemFillColor];
    label.textAlignment = NSTextAlignmentCenter;
    label.layer.cornerRadius = 3.5;
    label.layer.cornerCurve = kCACornerCurveContinuous;
    label.clipsToBounds = YES;
    label.hidden = YES;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [label setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [label setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return label;
}

static BOOL NXColorIsOpaqueish(UIColor * _Nullable color) {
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

BOOL NXIsInOpaqueTableCell(UIView *view) {
    UIView *cursor = view.superview;
    while (cursor) {
        if ([cursor isKindOfClass:[UITableViewCell class]]) {
            UITableViewCell *cell = (UITableViewCell *)cursor;
            if (NXColorIsOpaqueish(cell.backgroundColor) ||
                NXColorIsOpaqueish(cell.contentView.backgroundColor) ||
                (cell.backgroundView != nil && NXColorIsOpaqueish(cell.backgroundView.backgroundColor))) {
                return YES;
            }
            if (@available(iOS 14.0, *)) {
                UIBackgroundConfiguration *cfg = cell.backgroundConfiguration;
                if (cfg && NXColorIsOpaqueish(cfg.backgroundColor)) {
                    return YES;
                }
            }
            return NO;
        }
        cursor = cursor.superview;
    }
    return NO;
}

void NXSyncEnclosingTableHeight(UIViewController *vc, BOOL animated) {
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

void NXPresentDeleteAddressPicker(UIViewController *presenter,
                                  NSArray<NXCallRecord *> *records,
                                  UIView * _Nullable sourceView,
                                  void (^ _Nullable onDeleted)(NSUInteger deletedCount)) {
    if (!presenter || records.count == 0) return;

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
        [NXCallActionPresenter presentDeleteConfirmationFromViewController:presenter
                                                                   address:uniqueAddresses.firstObject
                                                                 onDeleted:onDeleted];
        return;
    }

    UIAlertController *picker = [UIAlertController alertControllerWithTitle:NXLoc(@"选择要清空通话记录的号码", @"Select Number to Clear")
                                                                    message:nil
                                                             preferredStyle:UIAlertControllerStyleActionSheet];
    __weak UIViewController *weakPresenter = presenter;
    for (NSString *key in seenKeys) {
        NSString *addr = displayAddrByKey[key];
        NSUInteger cnt = countsByKey[key].unsignedIntegerValue;
        NSString *title = [NSString stringWithFormat:NXLoc(@"%@（%lu 条）", @"%@ (%lu)"),
                           [NXCallRecord formatPhoneNumber:addr],
                           (unsigned long)cnt];
        [picker addAction:[UIAlertAction actionWithTitle:title
                                                   style:UIAlertActionStyleDestructive
                                                 handler:^(__unused UIAlertAction *action) {
            UIViewController *strongPresenter = weakPresenter;
            if (strongPresenter) {
                [NXCallActionPresenter presentDeleteConfirmationFromViewController:strongPresenter
                                                                           address:addr
                                                                         onDeleted:onDeleted];
            }
        }]];
    }
    [picker addAction:[UIAlertAction actionWithTitle:NXLoc(@"取消", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];

    if (picker.popoverPresentationController && sourceView) {
        picker.popoverPresentationController.sourceView = sourceView;
        picker.popoverPresentationController.sourceRect = sourceView.bounds;
    }

    [presenter presentViewController:picker animated:YES completion:nil];
}
