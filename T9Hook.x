#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "NXCallRecord.h"
#import "NXT9SearchEngine.h"
#import "NXT9OverlayView.h"

@interface PHAbstractDialerView : UIView
@property (nonatomic, strong) UIView *lcdView;
@property (nonatomic, strong) UIView *phonePadView;
@end

@interface DialerController : UIViewController
@property (nonatomic, readonly) PHAbstractDialerView *dialerView;
- (void)dialerViewTextDidChange:(id)view;
@end

@interface NSObject (NXT9LCDCompat)
- (NSString *)text;
- (void)setText:(NSString *)text needsFormat:(BOOL)needsFormat;
- (void)setText:(NSString *)text;
- (UITextField *)numberTextField;
@end

static const void *kNXT9OverlayKey = &kNXT9OverlayKey;
static const void *kNXT9LastDigitsKey = &kNXT9LastDigitsKey;

static NSString *NXReadDialerDigits(DialerController *dc) {
    if (!dc) return @"";
    PHAbstractDialerView *dv = dc.dialerView;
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

static void NXAttachT9OverlayIfNeeded(DialerController *dc) {
    if (!dc) return;
    PHAbstractDialerView *dv = dc.dialerView;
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

    __weak DialerController *weakDC = dc;
    __weak NXT9OverlayView *weakOverlay = overlay;

    overlay.onDialNumber = ^(NSString *number) {
        NSURL *url = [NXCallRecord dialURLForAddress:number isVideo:NO];
        if (url) {
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        }
    };

    overlay.onFillNumber = ^(NSString *number) {
        DialerController *strongDC = weakDC;
        if (!strongDC) return;
        PHAbstractDialerView *dialerView = strongDC.dialerView;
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
    [[NXT9SearchEngine sharedEngine] warmUpIfNeeded];
}

static void NXDialerSyncT9(DialerController *dc) {
    if (!dc) return;
    NXAttachT9OverlayIfNeeded(dc);

    NXT9OverlayView *overlay = objc_getAssociatedObject(dc, kNXT9OverlayKey);
    if (!overlay) return;

    NSString *digits = NXReadDialerDigits(dc) ?: @"";
    NSString *prevDigits = objc_getAssociatedObject(dc, kNXT9LastDigitsKey);
    if (prevDigits && [prevDigits isEqualToString:digits]) {
        return;
    }
    objc_setAssociatedObject(dc, kNXT9LastDigitsKey, digits, OBJC_ASSOCIATION_COPY_NONATOMIC);

    if (digits.length == 0) {
        [overlay updateWithResults:@[] queryDigits:@""];
        return;
    }

    __weak DialerController *weakDC = dc;
    __weak NXT9OverlayView *weakOverlay = overlay;
    [[NXT9SearchEngine sharedEngine] searchWithDigits:digits completion:^(NSArray<NXT9SearchResult *> *results) {
        DialerController *strongDC = weakDC;
        NXT9OverlayView *strongOverlay = weakOverlay;
        if (!strongDC || !strongOverlay) return;

        NSString *currentDigits = objc_getAssociatedObject(strongDC, kNXT9LastDigitsKey);
        if (![currentDigits isEqualToString:digits]) {
            return;
        }
        if (strongDC.dialerView) {
            [strongDC.dialerView bringSubviewToFront:strongOverlay];
        }
        [strongOverlay updateWithResults:results queryDigits:digits];
    }];
}

%group NXT9DialerHook

%hook DialerController

- (void)viewDidLoad {
    %orig;
    NXAttachT9OverlayIfNeeded(self);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [[NXT9SearchEngine sharedEngine] warmUpIfNeeded];
    NXAttachT9OverlayIfNeeded(self);
    objc_setAssociatedObject(self, kNXT9LastDigitsKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    NXDialerSyncT9(self);
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    NXT9OverlayView *overlay = objc_getAssociatedObject(self, kNXT9OverlayKey);
    [overlay collapseIfNeeded];
}

- (void)phonePad:(id)pad appendString:(NSString *)str {
    %orig;
    NXDialerSyncT9(self);
}

- (void)phonePad:(id)pad appendString:(NSString *)str playDTMFTone:(BOOL)play {
    %orig;
    NXDialerSyncT9(self);
}

- (void)phonePad:(id)pad replaceLastDigitWithString:(NSString *)str {
    %orig;
    NXDialerSyncT9(self);
}

- (void)phonePadDeleteLastDigit:(id)pad {
    %orig;
    NXDialerSyncT9(self);
}

- (void)dialerView:(id)view stringWasPasted:(NSString *)str {
    %orig;
    NXDialerSyncT9(self);
}

- (void)dialerViewTextDidChange:(id)view {
    %orig;
    NXDialerSyncT9(self);
}

%end

%end

%ctor {
    @autoreleasepool {
        if (objc_getClass("DialerController") != Nil) {
            %init(NXT9DialerHook);
        }
    }
}
