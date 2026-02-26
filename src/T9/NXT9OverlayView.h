#import <UIKit/UIKit.h>
#import "NXT9SearchEngine.h"

NS_ASSUME_NONNULL_BEGIN

@interface NXT9OverlayView : UIView <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, copy, nullable) void (^onDialNumber)(NSString *number);
@property (nonatomic, copy, nullable) void (^onFillNumber)(NSString *number);

- (void)updateWithResults:(NSArray<NXT9SearchResult *> *)results queryDigits:(NSString *)queryDigits;
- (void)collapseIfNeeded;

@end

NS_ASSUME_NONNULL_END
