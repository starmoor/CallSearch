#import "NXT9OverlayView.h"
#import "NXCallUtils.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kT9RowHeight = 52.0;
static const NSUInteger kT9MaxExpandedRows = 4;

#pragma mark - NXT9CandidateCell

@interface NXT9CandidateCell : UITableViewCell

@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIButton *fillButton;
@property (nonatomic, copy, nullable) void (^onFillTap)(void);

@end

@implementation NXT9CandidateCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.accessibilityIdentifier = @"callsearch.t9.candidateCell";

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
        _titleLabel.textColor = [UIColor labelColor];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] init];
        _subtitleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
        _subtitleLabel.textColor = [UIColor secondaryLabelColor];
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_subtitleLabel];

        _fillButton = [UIButton buttonWithType:UIButtonTypeSystem];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightMedium];
        [_fillButton setImage:[UIImage systemImageNamed:@"arrow.up.left" withConfiguration:cfg] forState:UIControlStateNormal];
        _fillButton.tintColor = [UIColor systemBlueColor];
        _fillButton.accessibilityIdentifier = @"callsearch.t9.fillButton";
        _fillButton.accessibilityLabel = NXLoc(@"填入拨号栏", @"Fill Number");
        _fillButton.translatesAutoresizingMaskIntoConstraints = NO;
        [_fillButton addTarget:self action:@selector(nx_fillTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_fillButton];

        [NSLayoutConstraint activateConstraints:@[
            [_fillButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-6.0],
            [_fillButton.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_fillButton.widthAnchor constraintEqualToConstant:36.0],
            [_fillButton.heightAnchor constraintEqualToConstant:36.0],

            [_titleLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:14.0],
            [_titleLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:7.0],
            [_titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_fillButton.leadingAnchor constant:-4.0],

            [_subtitleLabel.leadingAnchor constraintEqualToAnchor:_titleLabel.leadingAnchor],
            [_subtitleLabel.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:2.0],
            [_subtitleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_fillButton.leadingAnchor constant:-4.0],
            [_subtitleLabel.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-6.0]
        ]];
    }
    return self;
}

- (void)nx_fillTapped {
    if (self.onFillTap) {
        self.onFillTap();
    }
}

@end

#pragma mark - NXT9OverlayView

@interface NXT9OverlayView ()

@property (nonatomic, strong) UIView *cardContainer;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *expandDivider;
@property (nonatomic, strong) UIButton *expandButton;

@property (nonatomic, strong) NSLayoutConstraint *heightConstraint;
@property (nonatomic, strong) NSLayoutConstraint *tableTrailingToEdgeConstraint;
@property (nonatomic, strong) NSLayoutConstraint *tableTrailingToExpandConstraint;

@property (nonatomic, copy) NSArray<NXT9SearchResult *> *results;
@property (nonatomic, assign) BOOL isExpanded;

@end

@implementation NXT9OverlayView

static NSString * const kT9CellId = @"NXT9CandidateCell";

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _results = @[];
        _isExpanded = NO;
        self.hidden = YES;
        self.accessibilityIdentifier = @"callsearch.t9.overlay";
        self.clipsToBounds = NO;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.14f;
        self.layer.shadowOffset = CGSizeMake(0.0, 3.0);
        self.layer.shadowRadius = 10.0;

        _cardContainer = [[UIView alloc] init];
        _cardContainer.layer.cornerRadius = 12.0;
        _cardContainer.layer.cornerCurve = kCACornerCurveContinuous;
        _cardContainer.layer.borderWidth = 1.0 / [UIScreen mainScreen].scale;
        _cardContainer.layer.borderColor = [UIColor separatorColor].CGColor;
        _cardContainer.clipsToBounds = YES;
        _cardContainer.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_cardContainer];

        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterial];
        _blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _blurView.translatesAutoresizingMaskIntoConstraints = NO;
        [_cardContainer addSubview:_blurView];

        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.dataSource = self;
        _tableView.delegate = self;
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.rowHeight = kT9RowHeight;
        _tableView.separatorInset = UIEdgeInsetsMake(0, 14.0, 0, 14.0);
        _tableView.showsVerticalScrollIndicator = YES;
        if (@available(iOS 15.0, *)) {
            _tableView.sectionHeaderTopPadding = 0;
        }
        _tableView.accessibilityIdentifier = @"callsearch.t9.candidatesTable";
        _tableView.translatesAutoresizingMaskIntoConstraints = NO;
        [_tableView registerClass:[NXT9CandidateCell class] forCellReuseIdentifier:kT9CellId];
        [_blurView.contentView addSubview:_tableView];

        _expandDivider = [[UIView alloc] init];
        _expandDivider.backgroundColor = [UIColor separatorColor];
        _expandDivider.hidden = YES;
        _expandDivider.translatesAutoresizingMaskIntoConstraints = NO;
        [_blurView.contentView addSubview:_expandDivider];

        _expandButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _expandButton.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.0 weight:UIFontWeightSemibold];
        _expandButton.titleLabel.numberOfLines = 2;
        _expandButton.titleLabel.textAlignment = NSTextAlignmentCenter;
        _expandButton.tintColor = [UIColor systemBlueColor];
        _expandButton.hidden = YES;
        _expandButton.accessibilityIdentifier = @"callsearch.t9.expandButton";
        _expandButton.translatesAutoresizingMaskIntoConstraints = NO;
        [_expandButton addTarget:self action:@selector(nx_toggleExpand) forControlEvents:UIControlEventTouchUpInside];
        [_blurView.contentView addSubview:_expandButton];

        _heightConstraint = [self.heightAnchor constraintEqualToConstant:kT9RowHeight];
        _tableTrailingToEdgeConstraint = [_tableView.trailingAnchor constraintEqualToAnchor:_blurView.contentView.trailingAnchor];
        _tableTrailingToExpandConstraint = [_tableView.trailingAnchor constraintEqualToAnchor:_expandDivider.leadingAnchor];

        CGFloat hairline = 1.0 / [UIScreen mainScreen].scale;
        [NSLayoutConstraint activateConstraints:@[
            _heightConstraint,

            [_cardContainer.topAnchor constraintEqualToAnchor:self.topAnchor],
            [_cardContainer.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [_cardContainer.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [_cardContainer.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],

            [_blurView.topAnchor constraintEqualToAnchor:_cardContainer.topAnchor],
            [_blurView.leadingAnchor constraintEqualToAnchor:_cardContainer.leadingAnchor],
            [_blurView.trailingAnchor constraintEqualToAnchor:_cardContainer.trailingAnchor],
            [_blurView.bottomAnchor constraintEqualToAnchor:_cardContainer.bottomAnchor],

            [_tableView.topAnchor constraintEqualToAnchor:_blurView.contentView.topAnchor],
            [_tableView.leadingAnchor constraintEqualToAnchor:_blurView.contentView.leadingAnchor],
            [_tableView.bottomAnchor constraintEqualToAnchor:_blurView.contentView.bottomAnchor],
            _tableTrailingToEdgeConstraint,

            [_expandDivider.topAnchor constraintEqualToAnchor:_blurView.contentView.topAnchor],
            [_expandDivider.bottomAnchor constraintEqualToAnchor:_blurView.contentView.bottomAnchor],
            [_expandDivider.widthAnchor constraintEqualToConstant:hairline],
            [_expandDivider.trailingAnchor constraintEqualToAnchor:_expandButton.leadingAnchor],

            [_expandButton.topAnchor constraintEqualToAnchor:_blurView.contentView.topAnchor],
            [_expandButton.bottomAnchor constraintEqualToAnchor:_blurView.contentView.bottomAnchor],
            [_expandButton.trailingAnchor constraintEqualToAnchor:_blurView.contentView.trailingAnchor],
            [_expandButton.widthAnchor constraintEqualToConstant:48.0]
        ]];
    }
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    self.cardContainer.layer.borderColor = [UIColor separatorColor].CGColor;
}

#pragma mark - Public State Updates

- (void)updateWithResults:(NSArray<NXT9SearchResult *> *)results queryDigits:(NSString *)queryDigits {
    self.results = results ?: @[];
    if (self.results.count == 0) {
        self.isExpanded = NO;
        self.hidden = YES;
        self.accessibilityIdentifier = @"callsearch.t9.overlay";
        self.heightConstraint.constant = kT9RowHeight;
        [self.tableView reloadData];
        return;
    }

    if (self.results.count <= 1) {
        self.isExpanded = NO;
    }

    self.hidden = NO;
    [self syncExpandControlsAnimated:NO];
    [self.tableView reloadData];
    if (self.results.count > 0) {
        [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]
                              atScrollPosition:UITableViewScrollPositionTop
                                      animated:NO];
    }
}

- (void)collapseIfNeeded {
    if (self.isExpanded) {
        self.isExpanded = NO;
        [self syncExpandControlsAnimated:YES];
    }
}

- (void)nx_toggleExpand {
    if (self.results.count <= 1) {
        return;
    }
    self.isExpanded = !self.isExpanded;
    [self syncExpandControlsAnimated:YES];
}

- (void)syncExpandControlsAnimated:(BOOL)animated {
    BOOL showExpand = (self.results.count > 1);
    self.expandButton.hidden = !showExpand;
    self.expandDivider.hidden = !showExpand;

    if (showExpand) {
        self.tableTrailingToEdgeConstraint.active = NO;
        self.tableTrailingToExpandConstraint.active = YES;
        NSString *title = self.isExpanded
            ? NXLoc(@"收起\n▴", @"Less\n▴")
            : [NSString stringWithFormat:NXLoc(@"%lu条\n▾", @"%lu\n▾"), (unsigned long)self.results.count];
        [self.expandButton setTitle:title forState:UIControlStateNormal];
        self.expandButton.accessibilityLabel = self.isExpanded
            ? NXLoc(@"收起候选列表", @"Collapse suggestions")
            : [NSString stringWithFormat:NXLoc(@"展开全部候选，共 %lu 条", @"Expand %lu suggestions"), (unsigned long)self.results.count];
    } else {
        self.tableTrailingToExpandConstraint.active = NO;
        self.tableTrailingToEdgeConstraint.active = YES;
    }

    NSUInteger visibleRows = self.isExpanded ? MIN(self.results.count, kT9MaxExpandedRows) : 1;
    CGFloat targetHeight = (CGFloat)visibleRows * kT9RowHeight;

    if (fabs(self.heightConstraint.constant - targetHeight) > 0.5) {
        self.heightConstraint.constant = targetHeight;
        if (animated && self.superview) {
            [UIView animateWithDuration:0.22
                                  delay:0.0
                                options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
                             animations:^{
                [self.superview layoutIfNeeded];
            } completion:nil];
        }
    }
}

#pragma mark - Highlight Helper

+ (NSAttributedString *)attributedAddress:(NSString *)address
                               matchRange:(NSRange)matchRange
                                baseColor:(UIColor *)baseColor
                                 baseFont:(UIFont *)baseFont
                                   suffix:(nullable NSString *)suffix {
    NSString *fullText = suffix.length > 0
        ? [NSString stringWithFormat:@"%@ · %@", address, suffix]
        : address;
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:fullText
                                                                             attributes:@{
        NSForegroundColorAttributeName: baseColor,
        NSFontAttributeName: baseFont
    }];

    if (matchRange.location != NSNotFound && NSMaxRange(matchRange) <= address.length) {
        static UIFont *titleBoldFont = nil;
        static UIFont *subtitleBoldFont = nil;
        static dispatch_once_t fontOnce;
        dispatch_once(&fontOnce, ^{
            titleBoldFont = [UIFont systemFontOfSize:15.5 weight:UIFontWeightBold];
            subtitleBoldFont = [UIFont systemFontOfSize:12.5 weight:UIFontWeightBold];
        });
        UIFont *boldFont = (fabs(baseFont.pointSize - 15.5) < 0.1)
            ? titleBoldFont
            : ((fabs(baseFont.pointSize - 12.5) < 0.1)
                ? subtitleBoldFont
                : [UIFont systemFontOfSize:baseFont.pointSize weight:UIFontWeightBold]);
        [attr addAttributes:@{
            NSForegroundColorAttributeName: [UIColor systemBlueColor],
            NSFontAttributeName: boldFont
        } range:matchRange];
    }
    return attr;
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.results.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NXT9CandidateCell *cell = [tableView dequeueReusableCellWithIdentifier:kT9CellId forIndexPath:indexPath];
    NXT9SearchResult *res = self.results[(NSUInteger)indexPath.row];
    NXT9Candidate *cand = res.candidate;

    if (cand.isContact) {
        cell.titleLabel.text = cand.displayName;
        cell.subtitleLabel.attributedText = [NXT9OverlayView attributedAddress:cand.address
                                                                   matchRange:res.matchedNumberRange
                                                                    baseColor:[UIColor secondaryLabelColor]
                                                                     baseFont:cell.subtitleLabel.font
                                                                       suffix:cand.subtitle];
    } else {
        cell.titleLabel.attributedText = [NXT9OverlayView attributedAddress:cand.address
                                                                matchRange:res.matchedNumberRange
                                                                 baseColor:[UIColor labelColor]
                                                                  baseFont:cell.titleLabel.font
                                                                    suffix:nil];
        cell.subtitleLabel.text = cand.subtitle.length > 0 ? cand.subtitle : NXLoc(@"历史通话号码", @"Call History");
    }

    cell.accessibilityLabel = cand.isContact
        ? [NSString stringWithFormat:@"%@, %@", cand.displayName ?: @"", cand.address ?: @""]
        : [NSString stringWithFormat:@"%@, %@", cand.address ?: @"", cand.subtitle.length > 0 ? cand.subtitle : NXLoc(@"历史通话号码", @"Call History")];

    __weak typeof(self) weakSelf = self;
    NSString *addr = cand.address;
    cell.onFillTap = ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf && strongSelf.onFillNumber && addr.length > 0) {
            strongSelf.onFillNumber(addr);
        }
    };

    return cell;
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NXT9SearchResult *res = self.results[(NSUInteger)indexPath.row];
    if (self.onDialNumber && res.candidate.address.length > 0) {
        self.onDialNumber(res.candidate.address);
    }
}

@end
