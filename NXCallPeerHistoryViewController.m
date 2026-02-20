#import "NXCallPeerHistoryViewController.h"
#import "NXCallHistoryEngine.h"
#import "NXCallActionPresenter.h"
#import <Contacts/Contacts.h>
#import <ContactsUI/ContactsUI.h>

#pragma mark - NXPeerMonthSection

@interface NXPeerMonthSection : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, strong) NSMutableArray<NXCallRecord *> *records;
@end

@implementation NXPeerMonthSection
@end

#pragma mark - NXPeerCallRowCell

@interface NXPeerCallRowCell : UITableViewCell

@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UILabel *durationLabel;

@end

@implementation NXPeerCallRowCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        _iconView = [[UIImageView alloc] init];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_iconView];

        _timeLabel = [[UILabel alloc] init];
        _timeLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        _timeLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _timeLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_timeLabel];

        _detailLabel = [[UILabel alloc] init];
        _detailLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        _detailLabel.textColor = [UIColor secondaryLabelColor];
        _detailLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _detailLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_detailLabel];

        _durationLabel = [[UILabel alloc] init];
        _durationLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        _durationLabel.textColor = [UIColor secondaryLabelColor];
        _durationLabel.textAlignment = NSTextAlignmentRight;
        _durationLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [_durationLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_durationLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [self.contentView addSubview:_durationLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_iconView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16.0],
            [_iconView.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_iconView.widthAnchor constraintEqualToConstant:20.0],
            [_iconView.heightAnchor constraintEqualToConstant:20.0],

            [_durationLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16.0],
            [_durationLabel.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],

            [_timeLabel.leadingAnchor constraintEqualToAnchor:_iconView.trailingAnchor constant:12.0],
            [_timeLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:10.0],
            [_timeLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_durationLabel.leadingAnchor constant:-10.0],

            [_detailLabel.leadingAnchor constraintEqualToAnchor:_timeLabel.leadingAnchor],
            [_detailLabel.topAnchor constraintEqualToAnchor:_timeLabel.bottomAnchor constant:3.0],
            [_detailLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_durationLabel.leadingAnchor constant:-10.0],
            [_detailLabel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-10.0]
        ]];
    }
    return self;
}

@end

#pragma mark - NXCallPeerHistoryViewController

@interface NXCallPeerHistoryViewController ()

@property (nonatomic, strong) NXCallRecord *seedRecord;
@property (nonatomic, assign) NXCallSearchScope currentScope;
@property (nonatomic, copy) NSArray<NXPeerMonthSection *> *sections;
@property (nonatomic, strong, nullable) NXCallPeerStats *stats;
@property (nonatomic, assign) BOOL hasMultipleAddresses;

@property (nonatomic, strong) UIView *topContainer;
@property (nonatomic, strong) UILabel *peerSubtitleLabel;
@property (nonatomic, strong) UILabel *totalCountValueLabel;
@property (nonatomic, strong) UILabel *outgoingCountValueLabel;
@property (nonatomic, strong) UILabel *incomingCountValueLabel;
@property (nonatomic, strong) UILabel *missedCountValueLabel;
@property (nonatomic, strong) UILabel *summaryLineLabel;
@property (nonatomic, strong) UISegmentedControl *scopeControl;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;

@end

@implementation NXCallPeerHistoryViewController

static NSString * const kPeerCellIdentifier = @"NXPeerCallRowCell";

- (instancetype)initWithSeedRecord:(NXCallRecord *)record {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _seedRecord = record;
        _currentScope = NXCallSearchScopeAll;
        _sections = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.title = self.seedRecord.displayName.length > 0 ? self.seedRecord.displayName : @"往来记录";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    if (self.navigationController == nil || self.navigationController.viewControllers.firstObject == self) {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"完成"
                                                                                  style:UIBarButtonItemStyleDone
                                                                                 target:self
                                                                                 action:@selector(nx_doneTapped)];
    }

    [self setupViews];
    [self loadHistory];
}

- (UIButton *)actionPillButtonWithTitle:(NSString *)title symbol:(NSString *)symbol selector:(SEL)selector {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.backgroundColor = [UIColor tertiarySystemFillColor];
    btn.layer.cornerRadius = 15.0;
    btn.layer.cornerCurve = kCACornerCurveContinuous;
    btn.translatesAutoresizingMaskIntoConstraints = NO;

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];
    UIImage *img = [UIImage systemImageNamed:symbol withConfiguration:cfg];
    [btn setImage:img forState:UIControlStateNormal];
    [btn setTitle:[NSString stringWithFormat:@" %@", title] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    btn.tintColor = [UIColor systemBlueColor];
    [btn setTitleColor:[UIColor systemBlueColor] forState:UIControlStateNormal];
    [btn setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [btn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [btn addTarget:self action:selector forControlEvents:UIControlEventTouchUpInside];

    [NSLayoutConstraint activateConstraints:@[
        [btn.heightAnchor constraintEqualToConstant:30.0],
        [btn.widthAnchor constraintGreaterThanOrEqualToConstant:64.0]
    ]];
    return btn;
}

- (UIView *)statColumnWithTitle:(NSString *)title outValueLabel:(UILabel * __strong *)outLabel {
    UIView *col = [[UIView alloc] init];
    col.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *valLabel = [[UILabel alloc] init];
    valLabel.text = @"-";
    valLabel.font = [UIFont monospacedDigitSystemFontOfSize:20 weight:UIFontWeightSemibold];
    valLabel.textColor = [UIColor labelColor];
    valLabel.textAlignment = NSTextAlignmentCenter;
    valLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [col addSubview:valLabel];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = title;
    titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    titleLabel.textColor = [UIColor secondaryLabelColor];
    titleLabel.textAlignment = NSTextAlignmentCenter;
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [col addSubview:titleLabel];

    [NSLayoutConstraint activateConstraints:@[
        [valLabel.topAnchor constraintEqualToAnchor:col.topAnchor constant:10.0],
        [valLabel.leadingAnchor constraintEqualToAnchor:col.leadingAnchor constant:4.0],
        [valLabel.trailingAnchor constraintEqualToAnchor:col.trailingAnchor constant:-4.0],

        [titleLabel.topAnchor constraintEqualToAnchor:valLabel.bottomAnchor constant:2.0],
        [titleLabel.leadingAnchor constraintEqualToAnchor:col.leadingAnchor constant:4.0],
        [titleLabel.trailingAnchor constraintEqualToAnchor:col.trailingAnchor constant:-4.0],
        [titleLabel.bottomAnchor constraintEqualToAnchor:col.bottomAnchor constant:-10.0]
    ]];

    *outLabel = valLabel;
    return col;
}

- (void)setupViews {
    _topContainer = [[UIView alloc] init];
    _topContainer.backgroundColor = [UIColor systemGroupedBackgroundColor];
    _topContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_topContainer];

    // Row 1: Peer subtitle + quick action buttons
    UIView *infoRow = [[UIView alloc] init];
    infoRow.translatesAutoresizingMaskIntoConstraints = NO;
    [_topContainer addSubview:infoRow];

    _peerSubtitleLabel = [[UILabel alloc] init];
    _peerSubtitleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    _peerSubtitleLabel.textColor = [UIColor secondaryLabelColor];
    _peerSubtitleLabel.numberOfLines = 2;
    _peerSubtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [infoRow addSubview:_peerSubtitleLabel];

    NSMutableArray<NSString *> *subParts = [NSMutableArray array];
    if (self.seedRecord.address.length > 0 && ![self.seedRecord.address isEqualToString:self.seedRecord.displayName]) {
        [subParts addObject:self.seedRecord.address];
    }
    if (self.seedRecord.location.length > 0) {
        [subParts addObject:self.seedRecord.location];
    }
    if (subParts.count == 0 && self.seedRecord.address.length > 0) {
        [subParts addObject:self.seedRecord.address];
    }
    _peerSubtitleLabel.text = subParts.count > 0 ? [subParts componentsJoinedByString:@" · "] : @"无号码详情";

    UIStackView *actionStack = [[UIStackView alloc] init];
    actionStack.axis = UILayoutConstraintAxisHorizontal;
    actionStack.spacing = 8.0;
    actionStack.translatesAutoresizingMaskIntoConstraints = NO;
    [actionStack setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [actionStack setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [infoRow addSubview:actionStack];

    if (self.seedRecord.address.length > 0) {
        [actionStack addArrangedSubview:[self actionPillButtonWithTitle:@"拨打" symbol:@"phone.fill" selector:@selector(nx_dialPrimary)]];
        [actionStack addArrangedSubview:[self actionPillButtonWithTitle:@"短信" symbol:@"message.fill" selector:@selector(nx_smsPrimary)]];
    }
    if (!self.hideContactButton && self.seedRecord.contactIdentifier.length > 0) {
        [actionStack addArrangedSubview:[self actionPillButtonWithTitle:@"联系人" symbol:@"person.crop.circle" selector:@selector(nx_openContact)]];
    }

    // Row 2: 4-column symmetric stats card
    UIView *statsCard = [[UIView alloc] init];
    statsCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    statsCard.layer.cornerRadius = 12.0;
    statsCard.layer.cornerCurve = kCACornerCurveContinuous;
    statsCard.translatesAutoresizingMaskIntoConstraints = NO;
    [_topContainer addSubview:statsCard];

    UILabel *totalLbl = nil, *outLbl = nil, *inLbl = nil, *missLbl = nil;
    UIView *totalCol = [self statColumnWithTitle:@"总计" outValueLabel:&totalLbl];
    UIView *outCol = [self statColumnWithTitle:@"呼出" outValueLabel:&outLbl];
    UIView *inCol = [self statColumnWithTitle:@"呼入" outValueLabel:&inLbl];
    UIView *missCol = [self statColumnWithTitle:@"未接" outValueLabel:&missLbl];
    _totalCountValueLabel = totalLbl;
    _outgoingCountValueLabel = outLbl;
    _incomingCountValueLabel = inLbl;
    _missedCountValueLabel = missLbl;

    UIStackView *statsStack = [[UIStackView alloc] initWithArrangedSubviews:@[totalCol, outCol, inCol, missCol]];
    statsStack.axis = UILayoutConstraintAxisHorizontal;
    statsStack.distribution = UIStackViewDistributionFillEqually;
    statsStack.translatesAutoresizingMaskIntoConstraints = NO;
    [statsCard addSubview:statsStack];

    // Row 3: Duration & date range summary
    _summaryLineLabel = [[UILabel alloc] init];
    _summaryLineLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    _summaryLineLabel.textColor = [UIColor secondaryLabelColor];
    _summaryLineLabel.textAlignment = NSTextAlignmentCenter;
    _summaryLineLabel.text = @"正在统计往来记录…";
    _summaryLineLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_topContainer addSubview:_summaryLineLabel];

    // Row 4: Scope segmented control
    _scopeControl = [[UISegmentedControl alloc] initWithItems:@[@"全部", @"未接", @"呼出", @"呼入"]];
    _scopeControl.selectedSegmentIndex = 0;
    _scopeControl.translatesAutoresizingMaskIntoConstraints = NO;
    [_scopeControl addTarget:self action:@selector(nx_scopeChanged) forControlEvents:UIControlEventValueChanged];
    [_topContainer addSubview:_scopeControl];

    UIView *separator = [[UIView alloc] init];
    separator.backgroundColor = [UIColor separatorColor];
    separator.translatesAutoresizingMaskIntoConstraints = NO;
    [_topContainer addSubview:separator];
    CGFloat hairline = 1.0 / [UIScreen mainScreen].scale;

    // Table view
    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = UITableViewAutomaticDimension;
    _tableView.estimatedRowHeight = 58.0;
    _tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [_tableView registerClass:[NXPeerCallRowCell class] forCellReuseIdentifier:kPeerCellIdentifier];
    [self.view addSubview:_tableView];

    _emptyLabel = [[UILabel alloc] init];
    _emptyLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    _emptyLabel.textColor = [UIColor secondaryLabelColor];
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.hidden = YES;
    _emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_emptyLabel];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_topContainer.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [_topContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_topContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

        [infoRow.topAnchor constraintEqualToAnchor:_topContainer.topAnchor constant:8.0],
        [infoRow.leadingAnchor constraintEqualToAnchor:_topContainer.leadingAnchor constant:16.0],
        [infoRow.trailingAnchor constraintEqualToAnchor:_topContainer.trailingAnchor constant:-16.0],

        [_peerSubtitleLabel.leadingAnchor constraintEqualToAnchor:infoRow.leadingAnchor],
        [_peerSubtitleLabel.centerYAnchor constraintEqualToAnchor:infoRow.centerYAnchor],
        [_peerSubtitleLabel.topAnchor constraintGreaterThanOrEqualToAnchor:infoRow.topAnchor],
        [_peerSubtitleLabel.bottomAnchor constraintLessThanOrEqualToAnchor:infoRow.bottomAnchor],

        [actionStack.leadingAnchor constraintGreaterThanOrEqualToAnchor:_peerSubtitleLabel.trailingAnchor constant:10.0],
        [actionStack.trailingAnchor constraintEqualToAnchor:infoRow.trailingAnchor],
        [actionStack.topAnchor constraintGreaterThanOrEqualToAnchor:infoRow.topAnchor],
        [actionStack.bottomAnchor constraintLessThanOrEqualToAnchor:infoRow.bottomAnchor],
        [actionStack.centerYAnchor constraintEqualToAnchor:infoRow.centerYAnchor],

        [statsCard.topAnchor constraintEqualToAnchor:infoRow.bottomAnchor constant:12.0],
        [statsCard.leadingAnchor constraintEqualToAnchor:_topContainer.leadingAnchor constant:16.0],
        [statsCard.trailingAnchor constraintEqualToAnchor:_topContainer.trailingAnchor constant:-16.0],

        [statsStack.topAnchor constraintEqualToAnchor:statsCard.topAnchor],
        [statsStack.leadingAnchor constraintEqualToAnchor:statsCard.leadingAnchor],
        [statsStack.trailingAnchor constraintEqualToAnchor:statsCard.trailingAnchor],
        [statsStack.bottomAnchor constraintEqualToAnchor:statsCard.bottomAnchor],

        [_summaryLineLabel.topAnchor constraintEqualToAnchor:statsCard.bottomAnchor constant:8.0],
        [_summaryLineLabel.leadingAnchor constraintEqualToAnchor:_topContainer.leadingAnchor constant:16.0],
        [_summaryLineLabel.trailingAnchor constraintEqualToAnchor:_topContainer.trailingAnchor constant:-16.0],

        [_scopeControl.topAnchor constraintEqualToAnchor:_summaryLineLabel.bottomAnchor constant:10.0],
        [_scopeControl.leadingAnchor constraintEqualToAnchor:_topContainer.leadingAnchor constant:16.0],
        [_scopeControl.trailingAnchor constraintEqualToAnchor:_topContainer.trailingAnchor constant:-16.0],

        [separator.topAnchor constraintEqualToAnchor:_scopeControl.bottomAnchor constant:10.0],
        [separator.leadingAnchor constraintEqualToAnchor:_topContainer.leadingAnchor],
        [separator.trailingAnchor constraintEqualToAnchor:_topContainer.trailingAnchor],
        [separator.heightAnchor constraintEqualToConstant:hairline],
        [separator.bottomAnchor constraintEqualToAnchor:_topContainer.bottomAnchor],

        [_tableView.topAnchor constraintEqualToAnchor:_topContainer.bottomAnchor],
        [_tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [_emptyLabel.centerXAnchor constraintEqualToAnchor:_tableView.centerXAnchor],
        [_emptyLabel.centerYAnchor constraintEqualToAnchor:_tableView.centerYAnchor]
    ]];
}

#pragma mark - Data Loading

- (void)loadHistory {
    __weak typeof(self) weakSelf = self;
    [[NXCallHistoryEngine sharedEngine] fetchHistoryForRecord:self.seedRecord
                                                        scope:self.currentScope
                                                   completion:^(NSArray<NXCallRecord *> *records, NXCallPeerStats *stats) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;

        strongSelf.stats = stats;
        [strongSelf updateStatsUI:stats];

        NSMutableSet<NSString *> *distinctDigits = [NSMutableSet set];
        for (NXCallRecord *rec in records) {
            if (rec.normalizedDigits.length > 0) {
                [distinctDigits addObject:[NXCallRecord stripChinaPrefix:rec.normalizedDigits]];
            } else if (rec.address.length > 0) {
                [distinctDigits addObject:rec.address.lowercaseString];
            }
        }
        strongSelf.hasMultipleAddresses = (distinctDigits.count > 1) || (strongSelf.seedRecord.contactIdentifier.length > 0);
        strongSelf.sections = [strongSelf groupRecordsByMonth:records];

        if (records.count == 0) {
            NSString *scopeName = @"通话";
            switch (strongSelf.currentScope) {
                case NXCallSearchScopeMissed: scopeName = @"未接通话"; break;
                case NXCallSearchScopeOutgoing: scopeName = @"呼出通话"; break;
                case NXCallSearchScopeIncoming: scopeName = @"呼入通话"; break;
                case NXCallSearchScopeAll: scopeName = @"通话"; break;
            }
            strongSelf.emptyLabel.text = [NSString stringWithFormat:@"暂无%@记录", scopeName];
            strongSelf.emptyLabel.hidden = NO;
        } else {
            strongSelf.emptyLabel.hidden = YES;
        }

        [strongSelf.tableView reloadData];
    }];
}

- (void)updateStatsUI:(NXCallPeerStats *)stats {
    self.totalCountValueLabel.text = [NSString stringWithFormat:@"%lu", (unsigned long)stats.totalCount];
    self.outgoingCountValueLabel.text = [NSString stringWithFormat:@"%lu", (unsigned long)stats.outgoingCount];
    self.incomingCountValueLabel.text = [NSString stringWithFormat:@"%lu", (unsigned long)stats.incomingCount];
    self.missedCountValueLabel.text = [NSString stringWithFormat:@"%lu", (unsigned long)stats.missedCount];
    self.missedCountValueLabel.textColor = stats.missedCount > 0 ? [UIColor systemRedColor] : [UIColor labelColor];

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    [parts addObject:[NSString stringWithFormat:@"累计通话 %@", [stats formattedTotalDuration]]];

    static NSDateFormatter *dayFmt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dayFmt = [[NSDateFormatter alloc] init];
        dayFmt.dateFormat = @"yyyy/MM/dd";
    });

    if (stats.firstCallDate && stats.lastCallDate) {
        NSString *firstStr = [dayFmt stringFromDate:stats.firstCallDate];
        NSString *lastStr = [dayFmt stringFromDate:stats.lastCallDate];
        if ([firstStr isEqualToString:lastStr]) {
            [parts addObject:lastStr];
        } else {
            [parts addObject:[NSString stringWithFormat:@"%@ – %@", firstStr, lastStr]];
        }
    }

    self.summaryLineLabel.text = [parts componentsJoinedByString:@" · "];
}

- (NSArray<NXPeerMonthSection *> *)groupRecordsByMonth:(NSArray<NXCallRecord *> *)records {
    static NSDateFormatter *monthFmt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        monthFmt = [[NSDateFormatter alloc] init];
        monthFmt.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
        monthFmt.dateFormat = @"yyyy年M月";
    });

    NSMutableArray<NXPeerMonthSection *> *sections = [NSMutableArray array];
    NSMutableDictionary<NSString *, NXPeerMonthSection *> *sectionMap = [NSMutableDictionary dictionary];

    for (NXCallRecord *rec in records) {
        NSString *key = rec.date ? [monthFmt stringFromDate:rec.date] : @"未知时间";
        NXPeerMonthSection *sec = sectionMap[key];
        if (!sec) {
            sec = [[NXPeerMonthSection alloc] init];
            sec.title = key;
            sec.records = [NSMutableArray array];
            sectionMap[key] = sec;
            [sections addObject:sec];
        }
        [sec.records addObject:rec];
    }
    return sections;
}

#pragma mark - Actions

- (void)nx_doneTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)nx_scopeChanged {
    NSInteger idx = self.scopeControl.selectedSegmentIndex;
    self.currentScope = (idx >= 0 && idx <= NXCallSearchScopeIncoming) ? (NXCallSearchScope)idx : NXCallSearchScopeAll;
    [self loadHistory];
}

- (void)nx_dialPrimary {
    [NXCallActionPresenter dialAddress:self.seedRecord.address isVideo:self.seedRecord.isVideo];
}

- (void)nx_smsPrimary {
    [NXCallActionPresenter openSMSForAddress:self.seedRecord.address];
}

- (void)nx_openContact {
    if (self.seedRecord.contactIdentifier.length == 0) return;
    CNContactStore *store = [[CNContactStore alloc] init];
    NSError *error = nil;
    NSArray<id<CNKeyDescriptor>> *keys = @[[CNContactViewController descriptorForRequiredKeys]];
    CNContact *contact = [store unifiedContactWithIdentifier:self.seedRecord.contactIdentifier keysToFetch:keys error:&error];
    if (!contact) return;

    CNContactViewController *cvc = [CNContactViewController viewControllerForContact:contact];
    [self.navigationController pushViewController:cvc animated:YES];
}

#pragma mark - Formatting Helpers

+ (NSString *)formatRowTimestamp:(nullable NSDate *)date {
    if (!date) return @"未知时间";

    static NSDateFormatter *timeWeekFmt = nil;
    static NSDateFormatter *monthDayWeekFmt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSLocale *zh = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
        timeWeekFmt = [[NSDateFormatter alloc] init];
        timeWeekFmt.locale = zh;
        timeWeekFmt.dateFormat = @"HH:mm · EEE";

        monthDayWeekFmt = [[NSDateFormatter alloc] init];
        monthDayWeekFmt.locale = zh;
        monthDayWeekFmt.dateFormat = @"MM-dd HH:mm · EEE";
    });

    NSCalendar *cal = [NSCalendar currentCalendar];
    if ([cal isDateInToday:date]) {
        return [NSString stringWithFormat:@"今天 %@", [timeWeekFmt stringFromDate:date]];
    }
    if ([cal isDateInYesterday:date]) {
        return [NSString stringWithFormat:@"昨天 %@", [timeWeekFmt stringFromDate:date]];
    }
    return [monthDayWeekFmt stringFromDate:date];
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.sections[(NSUInteger)section].records.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NXPeerMonthSection *sec = self.sections[(NSUInteger)section];
    return [NSString stringWithFormat:@"%@（%lu次）", sec.title, (unsigned long)sec.records.count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NXPeerCallRowCell *cell = [tableView dequeueReusableCellWithIdentifier:kPeerCellIdentifier forIndexPath:indexPath];
    NXCallRecord *rec = self.sections[(NSUInteger)indexPath.section].records[(NSUInteger)indexPath.row];

    NSString *symbolName = @"phone.arrow.down.left";
    UIColor *iconColor = [UIColor secondaryLabelColor];
    UIColor *titleColor = [UIColor labelColor];

    if (rec.direction == NXCallDirectionOutgoing) {
        symbolName = rec.isVideo ? @"video.fill" : @"phone.arrow.up.right";
    } else if (rec.direction == NXCallDirectionMissed) {
        symbolName = rec.isVideo ? @"video.slash.fill" : @"phone.down.fill";
        iconColor = [UIColor systemRedColor];
        titleColor = [UIColor systemRedColor];
    } else {
        symbolName = rec.isVideo ? @"video" : @"phone.arrow.down.left";
    }

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightMedium];
    cell.iconView.image = [UIImage systemImageNamed:symbolName withConfiguration:cfg];
    cell.iconView.tintColor = iconColor;

    cell.timeLabel.text = [NXCallPeerHistoryViewController formatRowTimestamp:rec.date];
    cell.timeLabel.textColor = titleColor;

    NSMutableArray<NSString *> *detailParts = [NSMutableArray array];
    [detailParts addObject:[rec directionDisplayName]];
    [detailParts addObject:[rec serviceDisplayName]];
    if (self.hasMultipleAddresses && rec.address.length > 0 && ![rec.address isEqualToString:self.seedRecord.displayName]) {
        [detailParts addObject:rec.address];
    } else if (rec.location.length > 0 && ![rec.location isEqualToString:self.seedRecord.location]) {
        [detailParts addObject:rec.location];
    }
    cell.detailLabel.text = [detailParts componentsJoinedByString:@" · "];
    cell.durationLabel.text = [rec formattedDuration];

    return cell;
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NXCallRecord *rec = self.sections[(NSUInteger)indexPath.section].records[(NSUInteger)indexPath.row];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];

    __weak typeof(self) weakSelf = self;
    [NXCallActionPresenter presentRecordDetailSheetFromViewController:self
                                                               record:rec
                                                                title:self.navigationItem.title
                                                           sourceView:cell
                                                       leadingActions:nil
                                                      trailingActions:nil
                                                            onDeleted:^(__unused NSUInteger deletedCount) {
        [weakSelf loadHistory];
    }];
}

@end
