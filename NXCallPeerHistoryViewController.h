#import <UIKit/UIKit.h>
#import "NXCallRecord.h"

NS_ASSUME_NONNULL_BEGIN

@interface NXCallPeerHistoryViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, assign) BOOL hideContactButton;

- (instancetype)initWithSeedRecord:(NXCallRecord *)record;

@end

NS_ASSUME_NONNULL_END
