#import "NXT9DialerCoordinator.h"
#import <objc/runtime.h>
#import "NXCallRecord.h"
#import "NXT9SearchEngine.h"
#import "NXT9OverlayView.h"

@interface PHAbstractDialerView : UIView
@property (nonatomic, strong) UIView *lcdView;
@property (nonatomic, strong) UIView *phonePadView;
@end

@interface NSObject (NXT9DialerCompat)
- (PHAbstractDialerView *)dialerView;
- (void)dialerViewTextDidChange:(id)view;
- (NSString *)text;
- (void)setText:(NSString *)text needsFormat:(BOOL)needsFormat;
- (void)setText:(NSString *)text;
- (UITextField *)numberTextField;
@end

@interface NXT9WeakControllerBox : NSObject
@property (nonatomic, weak, nullable) UIViewController *controller;
@end

@implementation NXT9WeakControllerBox
@end

static const void *kNXT9OverlayKey = &kNXT9OverlayKey;
static const void *kNXT9LastDigitsKey = &kNXT9LastDigitsKey;
static const void *kNXT9ObserverKey = &kNXT9ObserverKey;
static const void *kNXT9CachedDialerKey = &kNXT9CachedDialerKey;

static NSString *NXReadDialerDigits(UIViewController *dc) {
    if (!dc || ![dc respondsToSelector:@selector(dialerView)]) return @"";
    PHAbstractDialerView *dv = [dc dialerView];
    if (!dv || !dv.lcdView) return @"";
    UIView *lcd = dv.lcdView;
    NSString *raw = nil;
    if ([lcd respondsToSelector:@selector(text)]) {
        raw = [lcd text];
    } else if ([lcd respondsToSelector:@selector(numberTextField)]) {
        raw = [lcd numberTextField].text;
    }
    return [NXCallRecord normalizeDigits:raw];
}

static void NXRegisterDialerActiveObserverIfNeeded(UIViewController *dc) {
    if (!dc) return;
    if (objc_getAssociatedObject(dc, kNXT9ObserverKey)) return;

    __weak UIViewController *weakDC = dc;
    id token = [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                                 object:nil
                                                                  queue:[NSOperationQueue mainQueue]
                                                             usingBlock:^(__unused NSNotification *note) {
        UIViewController *strongDC = weakDC;
        if (!strongDC) return;
        objc_setAssociatedObject(strongDC, kNXT9LastDigitsKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        [NXT9DialerCoordinator syncT9ForDialerController:strongDC];
    }];
    objc_setAssociatedObject(dc, kNXT9ObserverKey, token, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@implementation NXT9DialerCoordinator

+ (nullable UIViewController *)dialerControllerForView:(nullable UIView *)view {
    if (!view) return nil;
    NXT9WeakControllerBox *cached = objc_getAssociatedObject(view, kNXT9CachedDialerKey);
    if (cached.controller) {
        return cached.controller;
    }
    Class dialerCls = objc_getClass("DialerController");
    if (!dialerCls) return nil;
    UIResponder *cursor = view;
    while (cursor) {
        if ([cursor isKindOfClass:dialerCls]) {
            UIViewController *dc = (UIViewController *)cursor;
            NXT9WeakControllerBox *box = [[NXT9WeakControllerBox alloc] init];
            box.controller = dc;
            objc_setAssociatedObject(view, kNXT9CachedDialerKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return dc;
        }
        cursor = cursor.nextResponder;
    }
    return nil;
}

+ (void)attachOverlayIfNeeded:(nullable UIViewController *)dc {
    if (!dc || ![dc respondsToSelector:@selector(dialerView)]) return;
    PHAbstractDialerView *dv = [dc dialerView];
    if (!dv || !dv.lcdView || !dv.phonePadView) {
        return;
    }
    if (![dv.phonePadView isDescendantOfView:dv]) {
        return;
    }

    NXT9OverlayView *existing = objc_getAssociatedObject(dc, kNXT9OverlayKey);
    if (existing) {
        if (existing.superview != dv) {
            [existing removeFromSuperview];
            objc_setAssociatedObject(dc, kNXT9OverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else {
            return;
        }
    }

    NXT9OverlayView *overlay = [[NXT9OverlayView alloc] initWithFrame:CGRectZero];
    overlay.translatesAutoresizingMaskIntoConstraints = NO;
    [dv addSubview:overlay];

    [NSLayoutConstraint activateConstraints:@[
        [overlay.leadingAnchor constraintEqualToAnchor:dv.leadingAnchor constant:16.0],
        [overlay.trailingAnchor constraintEqualToAnchor:dv.trailingAnchor constant:-16.0],
        [overlay.topAnchor constraintEqualToAnchor:dv.phonePadView.topAnchor constant:-58.0]
    ]];

    __weak UIViewController *weakDC = dc;
    __weak NXT9OverlayView *weakOverlay = overlay;

    overlay.onDialNumber = ^(NSString *number) {
        NSURL *url = [NXCallRecord dialURLForAddress:number isVideo:NO];
        if (url) {
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        }
    };

    overlay.onFillNumber = ^(NSString *number) {
        UIViewController *strongDC = weakDC;
        if (!strongDC || ![strongDC respondsToSelector:@selector(dialerView)]) return;
        PHAbstractDialerView *dialerView = [strongDC dialerView];
        UIView *lcd = dialerView.lcdView;
        if (lcd) {
            if ([lcd respondsToSelector:@selector(setText:needsFormat:)]) {
                [lcd setText:number needsFormat:YES];
            } else if ([lcd respondsToSelector:@selector(setText:)]) {
                [lcd setText:number];
            }
        }
        if ([strongDC respondsToSelector:@selector(dialerViewTextDidChange:)]) {
            [strongDC dialerViewTextDidChange:dialerView];
        }
        [weakOverlay collapseIfNeeded];
    };

    objc_setAssociatedObject(dc, kNXT9OverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NXRegisterDialerActiveObserverIfNeeded(dc);
    [[NXT9SearchEngine sharedEngine] warmUpIfNeeded];
}

+ (void)handleDialerWillAppear:(nullable UIViewController *)dc {
    if (!dc) return;
    [[NXT9SearchEngine sharedEngine] warmUpIfNeeded];
    [self attachOverlayIfNeeded:dc];
    objc_setAssociatedObject(dc, kNXT9LastDigitsKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [self syncT9ForDialerController:dc];
}

+ (void)handleDialerWillDisappear:(nullable UIViewController *)dc {
    if (!dc) return;
    NXT9OverlayView *overlay = objc_getAssociatedObject(dc, kNXT9OverlayKey);
    [overlay collapseIfNeeded];
}

+ (void)syncT9ForDialerController:(nullable UIViewController *)dc {
    if (!dc) return;
    [self attachOverlayIfNeeded:dc];

    NXT9OverlayView *overlay = objc_getAssociatedObject(dc, kNXT9OverlayKey);
    if (!overlay) return;

    NSString *digits = NXReadDialerDigits(dc) ?: @"";
    NSString *prevDigits = objc_getAssociatedObject(dc, kNXT9LastDigitsKey);
    if (prevDigits && [prevDigits isEqualToString:digits]) {
        if (digits.length == 0 && !overlay.hidden) {
            [overlay updateWithResults:@[] queryDigits:@""];
        }
        return;
    }
    objc_setAssociatedObject(dc, kNXT9LastDigitsKey, digits, OBJC_ASSOCIATION_COPY_NONATOMIC);

    if (digits.length == 0) {
        [overlay updateWithResults:@[] queryDigits:@""];
        return;
    }

    __weak UIViewController *weakDC = dc;
    __weak NXT9OverlayView *weakOverlay = overlay;
    [[NXT9SearchEngine sharedEngine] searchWithDigits:digits completion:^(NSArray<NXT9SearchResult *> *results) {
        UIViewController *strongDC = weakDC;
        NXT9OverlayView *strongOverlay = weakOverlay;
        if (!strongDC || !strongOverlay) return;

        NSString *currentDigits = objc_getAssociatedObject(strongDC, kNXT9LastDigitsKey);
        if (![currentDigits isEqualToString:digits]) {
            return;
        }
        if ([strongDC respondsToSelector:@selector(dialerView)]) {
            PHAbstractDialerView *dv = [strongDC dialerView];
            if (dv) {
                [dv bringSubviewToFront:strongOverlay];
            }
        }
        [strongOverlay updateWithResults:results queryDigits:digits];
    }];
}

+ (void)cleanupDialerController:(nullable UIViewController *)dc {
    if (!dc) return;
    id token = objc_getAssociatedObject(dc, kNXT9ObserverKey);
    if (token) {
        [[NSNotificationCenter defaultCenter] removeObserver:token];
        objc_setAssociatedObject(dc, kNXT9ObserverKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

@end
