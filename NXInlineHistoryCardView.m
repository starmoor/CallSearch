#import "NXInlineHistoryCardView.h"
#import <QuartzCore/QuartzCore.h>

static const NSUInteger kNXCollapsedRowLimit = 3;
static const NSUInteger kNXExpandedMaxVisibleRows = 9;
static const CGFloat kNXInlineRowHeight = 38.0;
static NSString * const kNXInlineRowCellId = @"NXInlineCallRowCell";

#pragma mark - NXInlineCallRowCell

@interface NXInlineCallRowCell : UITableViewCell
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *durationLabel;
@property (nonatomic, strong) UIView *bottomSeparator;
@end

@implementation NXInlineCallRowCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];

        _timeLabel = [[UILabel alloc] init];
        _timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:14.0 weight:UIFontWeightRegular];
        _timeLabel.textColor = [UIColor labelColor];
        _timeLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [_timeLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_timeLabel setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
        [self.contentView addSubview:_timeLabel];

        _statusLabel = [[UILabel alloc] init];
        _statusLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightRegular];
        _statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [_statusLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [self.contentView addSubview:_statusLabel];

        _durationLabel = [[UILabel alloc] init];
        _durationLabel.font = [UIFont monospacedDigitSystemFontOfSize:13.0 weight:UIFontWeightRegular];
        _durationLabel.textColor = [UIColor secondaryLabelColor];
        _durationLabel.textAlignment = NSTextAlignmentRight;
        _durationLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [_durationLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_durationLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [self.contentView addSubview:_durationLabel];

        _bottomSeparator = [[UIView alloc] init];
        _bottomSeparator.backgroundColor = [UIColor separatorColor];
        _bottomSeparator.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_bottomSeparator];

        CGFloat hairline = 1.0 / [UIScreen mainScreen].scale;
        [NSLayoutConstraint activateConstraints:@[
            [_timeLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:14.0],
            [_timeLabel.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_timeLabel.widthAnchor constraintGreaterThanOrEqualToConstant:92.0],

            [_durationLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-14.0],
            [_durationLabel.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],

            [_statusLabel.leadingAnchor constraintEqualToAnchor:_timeLabel.trailingAnchor constant:10.0],
            [_statusLabel.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_statusLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_durationLabel.leadingAnchor constant:-8.0],

            [_bottomSeparator.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:14.0],
            [_bottomSeparator.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
            [_bottomSeparator.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor],
            [_bottomSeparator.heightAnchor constraintEqualToConstant:hairline]
        ]];
    }
    return self;
}

+ (NSString *)formatCompactDate:(nullable NSDate *)date {
    if (!date) return @"未知时间";

    static NSDateFormatter *hmFmt = nil;
    static NSDateFormatter *mdhmFmt = nil;
    static NSDateFormatter *ymdhmFmt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        hmFmt = [[NSDateFormatter alloc] init];
        hmFmt.dateFormat = @"HH:mm";

        mdhmFmt = [[NSDateFormatter alloc] init];
        mdhmFmt.dateFormat = @"MM-dd HH:mm";

        ymdhmFmt = [[NSDateFormatter alloc] init];
        ymdhmFmt.dateFormat = @"yy/MM/dd HH:mm";
    });

    NSCalendar *cal = [NSCalendar currentCalendar];
    if ([cal isDateInToday:date]) {
        return [NSString stringWithFormat:@"今天 %@", [hmFmt stringFromDate:date]];
    }
    if ([cal isDateInYesterday:date]) {
        return [NSString stringWithFormat:@"昨天 %@", [hmFmt stringFromDate:date]];
    }
    NSInteger thisYear = [cal component:NSCalendarUnitYear fromDate:[NSDate date]];
    NSInteger dateYear = [cal component:NSCalendarUnitYear fromDate:date];
    if (thisYear == dateYear) {
        return [mdhmFmt stringFromDate:date];
    }
    return [ymdhmFmt stringFromDate:date];
}

- (void)configureWithRecord:(NXCallRecord *)record showSeparator:(BOOL)showSeparator {
    self.timeLabel.text = [NXInlineCallRowCell formatCompactDate:record.date];

    if (record.direction == NXCallDirectionMissed) {
        self.statusLabel.text = record.isVideo ? @"未接视频" : @"未接来电";
        self.statusLabel.textColor = [UIColor systemRedColor];
    } else if (record.direction == NXCallDirectionOutgoing) {
        self.statusLabel.text = record.isVideo ? @"呼出视频" : @"呼出";
        self.statusLabel.textColor = [UIColor secondaryLabelColor];
    } else {
        self.statusLabel.text = record.isVideo ? @"呼入视频" : @"呼入";
        self.statusLabel.textColor = [UIColor secondaryLabelColor];
    }

    if (record.serviceProvider.length > 0 &&
        [record.serviceProvider rangeOfString:@"Telephony" options:NSCaseInsensitiveSearch].location == NSNotFound) {
        NSString *svc = [record serviceDisplayName];
        if (svc.length > 0 && ![svc isEqualToString:@"电话"]) {
            self.statusLabel.text = [NSString stringWithFormat:@"%@ · %@", self.statusLabel.text, svc];
        }
    }

    self.durationLabel.text = (record.direction == NXCallDirectionMissed) ? @"" : [record formattedDuration];
    self.bottomSeparator.hidden = !showSeparator;
}

@end

#pragma mark - NXInlineHistoryCardView

@interface NXInlineHistoryCardView () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<NXCallRecord *> *records;
@property (nonatomic, strong, nullable) NXCallPeerStats *stats;
@property (nonatomic, assign) BOOL isExpanded;

@property (nonatomic, strong) UIStackView *mainStack;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *summaryLabel;
@property (nonatomic, strong) UIButton *deleteButton;
@property (nonatomic, strong) NSLayoutConstraint *summaryTrailingToSuper;
@property (nonatomic, strong) NSLayoutConstraint *summaryTrailingToDelete;
@property (nonatomic, strong) UIView *headerSeparator;

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSLayoutConstraint *tableHeightConstraint;

@property (nonatomic, strong) UIView *footerContainer;
@property (nonatomic, strong) UIButton *toggleButton;
@end

@implementation NXInlineHistoryCardView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _records = @[];
        _isExpanded = NO;
        self.clipsToBounds = YES;
        [self applyCardAppearance];
        [self setupSubviews];
    }
    return self;
}

- (void)setEmbeddedInCardCell:(BOOL)embeddedInCardCell {
    if (_embeddedInCardCell == embeddedInCardCell) return;
    _embeddedInCardCell = embeddedInCardCell;
    [self applyCardAppearance];
}

- (void)applyCardAppearance {
    if (_embeddedInCardCell) {
        self.backgroundColor = [UIColor clearColor];
        self.layer.cornerRadius = 0.0;
    } else {
        self.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        self.layer.cornerRadius = 12.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
    }
}

- (void)setupSubviews {
    CGFloat hairline = 1.0 / [UIScreen mainScreen].scale;

    _mainStack = [[UIStackView alloc] init];
    _mainStack.axis = UILayoutConstraintAxisVertical;
    _mainStack.alignment = UIStackViewAlignmentFill;
    _mainStack.spacing = 0.0;
    _mainStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_mainStack];

    // Header row
    UIView *headerView = [[UIView alloc] init];
    headerView.translatesAutoresizingMaskIntoConstraints = NO;

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.text = @"通话记录";
    _titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
    _titleLabel.textColor = [UIColor secondaryLabelColor];
    _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [headerView addSubview:_titleLabel];

    _summaryLabel = [[UILabel alloc] init];
    _summaryLabel.text = @"正在加载…";
    _summaryLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.5 weight:UIFontWeightRegular];
    _summaryLabel.textColor = [UIColor secondaryLabelColor];
    _summaryLabel.textAlignment = NSTextAlignmentRight;
    _summaryLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _summaryLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_summaryLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [headerView addSubview:_summaryLabel];

    _deleteButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *trashCfg = [UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightMedium];
    [_deleteButton setImage:[UIImage systemImageNamed:@"trash" withConfiguration:trashCfg] forState:UIControlStateNormal];
    _deleteButton.tintColor = [UIColor tertiaryLabelColor];
    _deleteButton.hidden = YES;
    _deleteButton.accessibilityLabel = @"按号码删除通话记录";
    _deleteButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_deleteButton addTarget:self action:@selector(nx_deleteTapped) forControlEvents:UIControlEventTouchUpInside];
    [headerView addSubview:_deleteButton];

    _headerSeparator = [[UIView alloc] init];
    _headerSeparator.backgroundColor = [UIColor separatorColor];
    _headerSeparator.translatesAutoresizingMaskIntoConstraints = NO;
    [headerView addSubview:_headerSeparator];

    _summaryTrailingToSuper = [_summaryLabel.trailingAnchor constraintEqualToAnchor:headerView.trailingAnchor constant:-14.0];
    _summaryTrailingToDelete = [_summaryLabel.trailingAnchor constraintEqualToAnchor:_deleteButton.leadingAnchor constant:-6.0];
    _summaryTrailingToSuper.active = YES;

    [NSLayoutConstraint activateConstraints:@[
        [headerView.heightAnchor constraintEqualToConstant:34.0],

        [_titleLabel.leadingAnchor constraintEqualToAnchor:headerView.leadingAnchor constant:14.0],
        [_titleLabel.centerYAnchor constraintEqualToAnchor:headerView.centerYAnchor],

        [_summaryLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:_titleLabel.trailingAnchor constant:8.0],
        [_summaryLabel.centerYAnchor constraintEqualToAnchor:headerView.centerYAnchor],

        [_deleteButton.trailingAnchor constraintEqualToAnchor:headerView.trailingAnchor constant:-8.0],
        [_deleteButton.centerYAnchor constraintEqualToAnchor:headerView.centerYAnchor],
        [_deleteButton.widthAnchor constraintEqualToConstant:28.0],
        [_deleteButton.heightAnchor constraintEqualToConstant:28.0],

        [_headerSeparator.leadingAnchor constraintEqualToAnchor:headerView.leadingAnchor constant:14.0],
        [_headerSeparator.trailingAnchor constraintEqualToAnchor:headerView.trailingAnchor],
        [_headerSeparator.bottomAnchor constraintEqualToAnchor:headerView.bottomAnchor],
        [_headerSeparator.heightAnchor constraintEqualToConstant:hairline]
    ]];

    [_mainStack addArrangedSubview:headerView];

    // Virtualized UITableView for rows
    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [UIColor clearColor];
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.rowHeight = kNXInlineRowHeight;
    _tableView.estimatedRowHeight = kNXInlineRowHeight;
    _tableView.scrollEnabled = NO;
    _tableView.alwaysBounceVertical = NO;
    _tableView.showsVerticalScrollIndicator = YES;
    _tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    if (@available(iOS 15.0, *)) {
        _tableView.sectionHeaderTopPadding = 0.0;
    }
    _tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [_tableView registerClass:[NXInlineCallRowCell class] forCellReuseIdentifier:kNXInlineRowCellId];

    _tableHeightConstraint = [_tableView.heightAnchor constraintEqualToConstant:0.0];
    _tableHeightConstraint.priority = UILayoutPriorityRequired;
    _tableHeightConstraint.active = YES;

    [_mainStack addArrangedSubview:_tableView];

    // Footer action bar
    _footerContainer = [[UIView alloc] init];
    _footerContainer.hidden = YES;
    _footerContainer.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *footerTopSep = [[UIView alloc] init];
    footerTopSep.backgroundColor = [UIColor separatorColor];
    footerTopSep.translatesAutoresizingMaskIntoConstraints = NO;
    [_footerContainer addSubview:footerTopSep];

    _toggleButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _toggleButton.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
    [_toggleButton setTitleColor:[UIColor systemBlueColor] forState:UIControlStateNormal];
    _toggleButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_toggleButton addTarget:self action:@selector(nx_toggleExpandTapped) forControlEvents:UIControlEventTouchUpInside];
    [_footerContainer addSubview:_toggleButton];

    [NSLayoutConstraint activateConstraints:@[
        [_footerContainer.heightAnchor constraintEqualToConstant:40.0],

        [footerTopSep.topAnchor constraintEqualToAnchor:_footerContainer.topAnchor],
        [footerTopSep.leadingAnchor constraintEqualToAnchor:_footerContainer.leadingAnchor constant:14.0],
        [footerTopSep.trailingAnchor constraintEqualToAnchor:_footerContainer.trailingAnchor],
        [footerTopSep.heightAnchor constraintEqualToConstant:hairline],

        [_toggleButton.leadingAnchor constraintEqualToAnchor:_footerContainer.leadingAnchor],
        [_toggleButton.trailingAnchor constraintEqualToAnchor:_footerContainer.trailingAnchor],
        [_toggleButton.topAnchor constraintEqualToAnchor:_footerContainer.topAnchor],
        [_toggleButton.bottomAnchor constraintEqualToAnchor:_footerContainer.bottomAnchor]
    ]];

    [_mainStack addArrangedSubview:_footerContainer];

    [NSLayoutConstraint activateConstraints:@[
        [_mainStack.topAnchor constraintEqualToAnchor:self.topAnchor],
        [_mainStack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_mainStack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_mainStack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor]
    ]];
}

#pragma mark - Public API

- (void)showLoading {
    self.records = @[];
    self.isExpanded = NO;
    self.summaryLabel.text = @"正在加载…";
    self.deleteButton.hidden = YES;
    self.summaryTrailingToDelete.active = NO;
    self.summaryTrailingToSuper.active = YES;
    self.headerSeparator.hidden = YES;
    self.footerContainer.hidden = YES;
    self.tableView.scrollEnabled = NO;
    self.tableHeightConstraint.constant = 0.0;
    [self.tableView reloadData];
}

- (void)updateWithRecords:(NSArray<NXCallRecord *> *)records stats:(nullable NXCallPeerStats *)stats {
    self.records = records ?: @[];
    self.stats = stats;

    if (self.records.count <= kNXCollapsedRowLimit) {
        self.isExpanded = NO;
    }

    BOOL showDel = (self.records.count > 0 && self.onDeleteTapped != nil);
    self.deleteButton.hidden = !showDel;
    self.summaryTrailingToSuper.active = !showDel;
    self.summaryTrailingToDelete.active = showDel;

    [self updateSummaryText];
    [self refreshLayoutAnimated:NO];
}

#pragma mark - Internal Rendering

- (NSUInteger)displayedRowCount {
    if (self.records.count == 0) return 0;
    return self.isExpanded ? self.records.count : MIN(self.records.count, kNXCollapsedRowLimit);
}

- (void)updateSummaryText {
    if (self.records.count == 0) {
        self.summaryLabel.text = @"暂无记录";
        return;
    }

    NSUInteger total = self.stats ? self.stats.totalCount : self.records.count;
    if (self.stats && self.stats.totalDuration > 0) {
        self.summaryLabel.text = [NSString stringWithFormat:@"共 %lu 次 · %@",
                                  (unsigned long)total,
                                  [self.stats formattedTotalDuration]];
    } else {
        self.summaryLabel.text = [NSString stringWithFormat:@"共 %lu 次", (unsigned long)total];
    }
}

- (void)refreshLayoutAnimated:(BOOL)animated {
    NSUInteger total = self.records.count;
    NSUInteger shownCount = [self displayedRowCount];
    self.headerSeparator.hidden = (shownCount == 0);

    NSUInteger maxVisibleRows = self.isExpanded ? kNXExpandedMaxVisibleRows : kNXCollapsedRowLimit;
    NSUInteger visibleRows = MIN(shownCount, maxVisibleRows);
    self.tableHeightConstraint.constant = visibleRows * kNXInlineRowHeight;

    BOOL scrollable = (self.isExpanded && shownCount > kNXExpandedMaxVisibleRows);
    self.tableView.scrollEnabled = scrollable;

    if (total <= kNXCollapsedRowLimit) {
        self.footerContainer.hidden = YES;
    } else {
        self.footerContainer.hidden = NO;
        if (self.isExpanded) {
            [self.toggleButton setTitle:@"收起" forState:UIControlStateNormal];
        } else {
            NSUInteger hiddenCount = total - kNXCollapsedRowLimit;
            [self.toggleButton setTitle:[NSString stringWithFormat:@"展开全部（还有 %lu 条）", (unsigned long)hiddenCount]
                               forState:UIControlStateNormal];
        }
    }

    [self.tableView reloadData];
    if (!self.isExpanded && shownCount > 0) {
        [self.tableView setContentOffset:CGPointZero animated:NO];
    }

    if (self.onHeightChanged) {
        self.onHeightChanged(animated);
    }

    if (animated && scrollable) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self.tableView flashScrollIndicators];
        });
    }
}

#pragma mark - Actions

- (void)nx_toggleExpandTapped {
    if (self.records.count <= kNXCollapsedRowLimit) return;
    self.isExpanded = !self.isExpanded;
    [self refreshLayoutAnimated:YES];
}

- (void)nx_deleteTapped {
    if (self.onDeleteTapped) {
        self.onDeleteTapped(self.deleteButton);
    }
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self displayedRowCount];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NXInlineCallRowCell *cell = [tableView dequeueReusableCellWithIdentifier:kNXInlineRowCellId forIndexPath:indexPath];
    NSUInteger row = (NSUInteger)indexPath.row;
    NSUInteger totalShown = [self displayedRowCount];
    NXCallRecord *rec = self.records[row];
    [cell configureWithRecord:rec showSeparator:(row + 1 < totalShown)];
    return cell;
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSUInteger row = (NSUInteger)indexPath.row;
    if (row >= self.records.count) return;
    NXCallRecord *rec = self.records[row];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    if (self.onSelectRecord) {
        self.onSelectRecord(rec, cell ?: self);
    }
}

@end
