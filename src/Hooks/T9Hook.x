// CallSearch 拨号盘 T9 Hook 薄胶水层：
// 仅负责监听 DialerController 与 LCD 文本变更，业务逻辑下沉至 NXT9DialerCoordinator。

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "NXCallDiag.h"
#import "NXT9DialerCoordinator.h"

@interface DialerController : UIViewController
@end

%group NXT9DialerHook

%hook DialerController

- (void)viewDidLoad {
    %orig;
    [NXT9DialerCoordinator attachOverlayIfNeeded:self];
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [NXT9DialerCoordinator handleDialerWillAppear:self];
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    [NXT9DialerCoordinator handleDialerWillDisappear:self];
}

- (void)phonePad:(id)pad appendString:(NSString *)str {
    %orig;
    [NXT9DialerCoordinator syncT9ForDialerController:self];
}

- (void)phonePad:(id)pad appendString:(NSString *)str playDTMFTone:(BOOL)play {
    %orig;
    [NXT9DialerCoordinator syncT9ForDialerController:self];
}

- (void)phonePad:(id)pad replaceLastDigitWithString:(NSString *)str {
    %orig;
    [NXT9DialerCoordinator syncT9ForDialerController:self];
}

- (void)phonePadDeleteLastDigit:(id)pad {
    %orig;
    [NXT9DialerCoordinator syncT9ForDialerController:self];
}

- (void)dialerView:(id)view stringWasPasted:(NSString *)str {
    %orig;
    [NXT9DialerCoordinator syncT9ForDialerController:self];
}

- (void)dialerViewTextDidChange:(id)view {
    %orig;
    [NXT9DialerCoordinator syncT9ForDialerController:self];
}

- (void)_clearDisplayIfNecessary {
    %orig;
    [NXT9DialerCoordinator syncT9ForDialerController:self];
}

- (void)dealloc {
    [NXT9DialerCoordinator cleanupDialerController:self];
    %orig;
}

%end

%end

%group NXT9LCDHook

%hook PHHandsetDialerLCDView

- (void)setText:(NSString *)text needsFormat:(BOOL)needsFormat {
    %orig;
    UIViewController *dc = [NXT9DialerCoordinator dialerControllerForView:(UIView *)self];
    if (dc) {
        [NXT9DialerCoordinator syncT9ForDialerController:dc];
    }
}

- (void)setText:(NSString *)text needsFormat:(BOOL)needsFormat name:(id)name label:(id)label {
    %orig;
    UIViewController *dc = [NXT9DialerCoordinator dialerControllerForView:(UIView *)self];
    if (dc) {
        [NXT9DialerCoordinator syncT9ForDialerController:dc];
    }
}

- (void)deleteCharacter {
    %orig;
    UIViewController *dc = [NXT9DialerCoordinator dialerControllerForView:(UIView *)self];
    if (dc) {
        [NXT9DialerCoordinator syncT9ForDialerController:dc];
    }
}

%end

%end

%group NXT9LCDTextFieldHook

%hook PHLCDViewTextField

- (void)setText:(NSString *)text {
    %orig;
    UIViewController *dc = [NXT9DialerCoordinator dialerControllerForView:(UIView *)self];
    if (dc) {
        [NXT9DialerCoordinator syncT9ForDialerController:dc];
    }
}

%end

%end

%ctor {
    @autoreleasepool {
        NXCallDiagInstallIfNeeded();
        BOOL hasDialer = (objc_getClass("DialerController") != Nil);
        BOOL hasLCD = (objc_getClass("PHHandsetDialerLCDView") != Nil);
        BOOL hasTextField = (objc_getClass("PHLCDViewTextField") != Nil);
        if (hasDialer) {
            %init(NXT9DialerHook);
        }
        if (hasLCD) {
            %init(NXT9LCDHook);
        }
        if (hasTextField) {
            %init(NXT9LCDTextFieldHook);
        }
        NXCallDiagRecordHookGroup(@"NXT9DialerHook", hasDialer);
        NXCallDiagRecordHookGroup(@"NXT9LCDHook", hasLCD);
        NXCallDiagRecordHookGroup(@"NXT9LCDTextFieldHook", hasTextField);
        NXCallLog(@"T9 ctor: dialer=%d lcd=%d textField=%d", hasDialer, hasLCD, hasTextField);
    }
}
