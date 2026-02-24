#import <UIKit/UIKit.h>
#import "NXCallRecord.h"

NS_ASSUME_NONNULL_BEGIN

@interface NXContactCallHeaderViewController : UIViewController

@property (nonatomic, copy, nullable) void (^onHistoryChanged)(void);

- (instancetype)initWithSeedRecord:(NXCallRecord *)record;

@end

NS_ASSUME_NONNULL_END
