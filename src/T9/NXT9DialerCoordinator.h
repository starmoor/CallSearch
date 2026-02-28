#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface NXT9DialerCoordinator : NSObject

+ (nullable UIViewController *)dialerControllerForView:(nullable UIView *)view;
+ (void)attachOverlayIfNeeded:(nullable UIViewController *)dialerController;
+ (void)handleDialerWillAppear:(nullable UIViewController *)dialerController;
+ (void)handleDialerWillDisappear:(nullable UIViewController *)dialerController;
+ (void)syncT9ForDialerController:(nullable UIViewController *)dialerController;
+ (void)cleanupDialerController:(nullable UIViewController *)dialerController;

@end

NS_ASSUME_NONNULL_END
