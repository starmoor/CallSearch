#import <UIKit/UIKit.h>
#import "NXCallRecord.h"

NS_ASSUME_NONNULL_BEGIN

@interface NXCallActionPresenter : NSObject

+ (void)dialAddress:(nullable NSString *)address isVideo:(BOOL)isVideo;
+ (void)openSMSForAddress:(nullable NSString *)address;
+ (NSString *)formatExactTimestamp:(nullable NSDate *)date;

+ (void)presentDeleteConfirmationFromViewController:(UIViewController *)presenter
                                            address:(NSString *)address
                                          onDeleted:(nullable void (^)(NSUInteger deletedCount))onDeleted;

+ (void)presentRecordDetailSheetFromViewController:(UIViewController *)presenter
                                            record:(NXCallRecord *)record
                                             title:(nullable NSString *)title
                                        sourceView:(nullable UIView *)sourceView
                                    leadingActions:(nullable NSArray<UIAlertAction *> *)leadingActions
                                   trailingActions:(nullable NSArray<UIAlertAction *> *)trailingActions
                                         onDeleted:(nullable void (^)(NSUInteger deletedCount))onDeleted;

@end

NS_ASSUME_NONNULL_END
