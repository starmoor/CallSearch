#import <UIKit/UIKit.h>
#import "NXCallRecord.h"

NS_ASSUME_NONNULL_BEGIN

@interface NXCallSearchHeaderView : UIView

@property (nonatomic, copy, nullable) void (^onTap)(void);

@end

@interface NXCallSearchResultsViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>

@end

NS_ASSUME_NONNULL_END
