#import "NXCallSearchHeaderView.h"
#import "NXCallUtils.h"
#import <QuartzCore/QuartzCore.h>

@interface NXCallSearchHeaderView ()
@property (nonatomic, strong) UIControl *pillControl;
@end

@implementation NXCallSearchHeaderView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.accessibilityIdentifier = @"callsearch.recents.searchHeader";

        _pillControl = [[UIControl alloc] init];
        _pillControl.backgroundColor = [UIColor tertiarySystemFillColor];
        _pillControl.layer.cornerRadius = 10.0;
        _pillControl.layer.cornerCurve = kCACornerCurveContinuous;
        _pillControl.translatesAutoresizingMaskIntoConstraints = NO;
        _pillControl.isAccessibilityElement = YES;
        _pillControl.accessibilityIdentifier = @"callsearch.recents.searchEntry";
        _pillControl.accessibilityLabel = NXLoc(@"搜索通话记录", @"Search Call History");
        _pillControl.accessibilityTraits = UIAccessibilityTraitButton | UIAccessibilityTraitSearchField;
        [_pillControl addTarget:self action:@selector(nx_touchDown) forControlEvents:UIControlEventTouchDown];
        [_pillControl addTarget:self action:@selector(nx_touchUp) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [_pillControl addTarget:self action:@selector(nx_didTap) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_pillControl];

        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightMedium];
        UIImageView *iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"magnifyingglass" withConfiguration:cfg]];
        iconView.tintColor = [UIColor secondaryLabelColor];
        iconView.contentMode = UIViewContentModeScaleAspectFit;
        iconView.userInteractionEnabled = NO;
        iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [_pillControl addSubview:iconView];

        UILabel *placeholderLabel = [[UILabel alloc] init];
        placeholderLabel.text = NXLoc(@"搜索通话记录", @"Search Call History");
        placeholderLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
        placeholderLabel.textColor = [UIColor secondaryLabelColor];
        placeholderLabel.userInteractionEnabled = NO;
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [_pillControl addSubview:placeholderLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_pillControl.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],
            [_pillControl.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-16.0],
            [_pillControl.topAnchor constraintEqualToAnchor:self.topAnchor constant:6.0],
            [_pillControl.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-6.0],
            [_pillControl.heightAnchor constraintEqualToConstant:36.0],

            [iconView.leadingAnchor constraintEqualToAnchor:_pillControl.leadingAnchor constant:10.0],
            [iconView.centerYAnchor constraintEqualToAnchor:_pillControl.centerYAnchor],
            [iconView.widthAnchor constraintEqualToConstant:18.0],
            [iconView.heightAnchor constraintEqualToConstant:18.0],

            [placeholderLabel.leadingAnchor constraintEqualToAnchor:iconView.trailingAnchor constant:6.0],
            [placeholderLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_pillControl.trailingAnchor constant:-10.0],
            [placeholderLabel.centerYAnchor constraintEqualToAnchor:_pillControl.centerYAnchor]
        ]];
    }
    return self;
}

- (void)nx_touchDown {
    self.pillControl.alpha = 0.7;
}

- (void)nx_touchUp {
    self.pillControl.alpha = 1.0;
}

- (void)nx_didTap {
    if (self.onTap) {
        self.onTap();
    }
}

@end

