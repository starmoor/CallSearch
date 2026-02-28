#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface NXRecentsHookCoordinator : NSObject

+ (nullable UITableView *)tableViewForController:(nullable UIViewController *)vc;
+ (void)attachSearchHeaderIfNeeded:(nullable UIViewController *)vc;
+ (void)syncSearchHeaderFrameIfNeeded:(nullable UIViewController *)vc;

+ (void)attachInlineHistoryCardIfNeeded:(nullable UIViewController *)vc;
+ (void)refreshInlineHistoryCard:(nullable UIViewController *)vc;
+ (void)syncInlineCardAppearanceAndHeight:(nullable UIViewController *)vc;

+ (void)installRecentsMultiSelectDelegatesOnClass:(nullable Class)cls;

@end

NS_ASSUME_NONNULL_END
