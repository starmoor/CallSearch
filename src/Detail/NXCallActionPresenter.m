#import "NXCallActionPresenter.h"
#import "NXCallHistoryEngine.h"

@implementation NXCallActionPresenter

+ (void)dialAddress:(nullable NSString *)address isVideo:(BOOL)isVideo {
    NSURL *url = [NXCallRecord dialURLForAddress:address isVideo:isVideo];
    if (url) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    }
}

+ (void)openSMSForAddress:(nullable NSString *)address {
    NSURL *url = [NXCallRecord smsURLForAddress:address];
    if (url) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    }
}

+ (NSString *)formatExactTimestamp:(nullable NSDate *)date {
    if (!date) return @"未知时间";
    static NSDateFormatter *exactFmt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        exactFmt = [[NSDateFormatter alloc] init];
        exactFmt.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    });
    return [exactFmt stringFromDate:date];
}

+ (void)presentDeleteConfirmationFromViewController:(UIViewController *)presenter
                                            address:(NSString *)address
                                          onDeleted:(nullable void (^)(NSUInteger deletedCount))onDeleted {
    if (!presenter || address.length == 0) return;

    __weak UIViewController *weakPresenter = presenter;
    [[NXCallHistoryEngine sharedEngine] countRecordsForAddress:address completion:^(NSUInteger count) {
        UIViewController *strongPresenter = weakPresenter;
        if (!strongPresenter) return;

        NSString *msg = count > 0
            ? [NSString stringWithFormat:@"将彻底删除号码 %@ 的全部 %lu 条通话记录（含系统记录与永久归档），此操作无法恢复。",
               address, (unsigned long)count]
            : [NSString stringWithFormat:@"将彻底删除号码 %@ 的全部通话记录（含系统记录与永久归档），此操作无法恢复。",
               address];

        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除此号码的全部通话记录"
                                                                       message:msg
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消"
                                                  style:UIAlertActionStyleCancel
                                                handler:nil]];

        NSString *delTitle = count > 0
            ? [NSString stringWithFormat:@"删除全部 %lu 条", (unsigned long)count]
            : @"删除全部";
        [alert addAction:[UIAlertAction actionWithTitle:delTitle
                                                  style:UIAlertActionStyleDestructive
                                                handler:^(__unused UIAlertAction *action) {
            [[NXCallHistoryEngine sharedEngine] deleteAllRecordsForAddress:address
                                                                completion:^(NSUInteger deletedCount, NSString * _Nullable errorMessage) {
                if (onDeleted) {
                    onDeleted(deletedCount);
                }
                UIViewController *innerPresenter = weakPresenter;
                if (errorMessage.length > 0 && innerPresenter) {
                    UIAlertController *errAlert = [UIAlertController alertControllerWithTitle:@"部分记录删除提示"
                                                                                      message:errorMessage
                                                                               preferredStyle:UIAlertControllerStyleAlert];
                    [errAlert addAction:[UIAlertAction actionWithTitle:@"好"
                                                                 style:UIAlertActionStyleDefault
                                                               handler:nil]];
                    [innerPresenter presentViewController:errAlert animated:YES completion:nil];
                }
            }];
        }]];

        [strongPresenter presentViewController:alert animated:YES completion:nil];
    }];
}

+ (void)presentRecordDetailSheetFromViewController:(UIViewController *)presenter
                                            record:(NXCallRecord *)record
                                             title:(nullable NSString *)title
                                        sourceView:(nullable UIView *)sourceView
                                    leadingActions:(nullable NSArray<UIAlertAction *> *)leadingActions
                                   trailingActions:(nullable NSArray<UIAlertAction *> *)trailingActions
                                         onDeleted:(nullable void (^)(NSUInteger deletedCount))onDeleted {
    if (!presenter || !record) return;

    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    [lines addObject:[NSString stringWithFormat:@"时间：%@", [self formatExactTimestamp:record.date]]];
    if (record.address.length > 0) {
        [lines addObject:[NSString stringWithFormat:@"对方：%@", [NXCallRecord formatPhoneNumber:record.address]]];
    }
    NSString *formattedLocal = record.simPhoneNumber.length > 0
        ? [NXCallRecord formatPhoneNumber:record.simPhoneNumber]
        : nil;
    NSString *localInfo = nil;
    if (record.simLabel.length > 0 && formattedLocal.length > 0) {
        localInfo = [NSString stringWithFormat:@"%@ · %@", record.simLabel, formattedLocal];
    } else if (record.simLabel.length > 0) {
        localInfo = record.simLabel;
    } else if (formattedLocal.length > 0) {
        localInfo = formattedLocal;
    }
    if (localInfo.length > 0) {
        [lines addObject:[NSString stringWithFormat:@"本机：%@", localInfo]];
    }
    NSString *svc = [record serviceDisplayName];
    if (svc.length > 0 && ![svc isEqualToString:@"语音"] && ![svc isEqualToString:@"电话"]) {
        [lines addObject:[NSString stringWithFormat:@"类型：%@ · %@", [record directionDisplayName], svc]];
    } else {
        [lines addObject:[NSString stringWithFormat:@"类型：%@", [record directionDisplayName]]];
    }
    [lines addObject:[NSString stringWithFormat:@"时长：%@", [record formattedDuration]]];
    if (record.location.length > 0) {
        [lines addObject:[NSString stringWithFormat:@"归属地：%@", record.location]];
    }

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title
                                                                   message:[lines componentsJoinedByString:@"\n"]
                                                            preferredStyle:UIAlertControllerStyleActionSheet];

    for (UIAlertAction *act in leadingActions) {
        [sheet addAction:act];
    }

    __weak UIViewController *weakPresenter = presenter;
    if (record.address.length > 0) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"拨打此号码"
                                                  style:UIAlertActionStyleDefault
                                                handler:^(__unused UIAlertAction *action) {
            [NXCallActionPresenter dialAddress:record.address isVideo:record.isVideo];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"发送短信"
                                                  style:UIAlertActionStyleDefault
                                                handler:^(__unused UIAlertAction *action) {
            [NXCallActionPresenter openSMSForAddress:record.address];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"复制号码"
                                                  style:UIAlertActionStyleDefault
                                                handler:^(__unused UIAlertAction *action) {
            [UIPasteboard generalPasteboard].string = record.address;
        }]];
    }

    for (UIAlertAction *act in trailingActions) {
        [sheet addAction:act];
    }

    if (record.address.length > 0) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"删除此号码的全部记录"
                                                  style:UIAlertActionStyleDestructive
                                                handler:^(__unused UIAlertAction *action) {
            UIViewController *strongPresenter = weakPresenter;
            if (strongPresenter) {
                [NXCallActionPresenter presentDeleteConfirmationFromViewController:strongPresenter
                                                                           address:record.address
                                                                         onDeleted:onDeleted];
            }
        }]];
    }

    [sheet addAction:[UIAlertAction actionWithTitle:@"取消"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];

    if (sheet.popoverPresentationController && sourceView) {
        sheet.popoverPresentationController.sourceView = sourceView;
        sheet.popoverPresentationController.sourceRect = sourceView.bounds;
    }

    [presenter presentViewController:sheet animated:YES completion:nil];
}

@end
