#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface NXDateRangePickerViewController : UIViewController

@property (nonatomic, strong, nullable) NSDate *initialStartDate;
@property (nonatomic, strong, nullable) NSDate *initialEndDate;
@property (nonatomic, copy, nullable) void (^onConfirm)(NSDate *startDate, NSDate *endDate);
@property (nonatomic, copy, nullable) void (^onCancel)(void);

@end

NS_ASSUME_NONNULL_END
