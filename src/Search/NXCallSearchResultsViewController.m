#import "NXCallSearchResultsViewController.h"
#import "NXCallResultCell.h"
#import "NXDateRangePickerViewController.h"
#import "NXContactCallHeaderViewController.h"
#import "NXCallHistoryEngine.h"
#import "NXCallActionPresenter.h"
#import "NXRecentsMultiSelectController.h"
#import <Contacts/Contacts.h>
#import <ContactsUI/ContactsUI.h>

@interface CNContactViewController (NXContactHeaderPrivate)
@property (nonatomic, strong, nullable) UIViewController *contactHeaderViewController;
@end

typedef NS_ENUM(NSInteger, NXCallDateFilter) {
    NXCallDateFilterAll = 0,
    NXCallDateFilterToday = 1,
    NXCallDateFilterLast7Days = 2,
    NXCallDateFilterLast30Days = 3,
    NXCallDateFilterCustom = 4,
};

@interface NXCallSearchResultsViewController ()

@property (nonatomic, strong) UIView *topContainer;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) UISegmentedControl *dateFilterControl;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *simFilterButton;
@property (nonatomic, strong) UIButton *missedButton;
@property (nonatomic, strong) UIButton *selectButton;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NXRecentsMultiSelectController *multiSelect;

@property (nonatomic, copy) NSArray<NXCallRecord *> *results;
@property (nonatomic, copy) NSString *currentQuery;
@property (nonatomic, assign) BOOL onlyMissed;
@property (nonatomic, copy, nullable) NSString *selectedSIMUUID;
@property (nonatomic, assign) NXCallDateFilter currentDateFilter;
@property (nonatomic, assign) NXCallDateFilter lastNonCustomFilter;
@property (nonatomic, strong, nullable) NSDate *customStartDate;
@property (nonatomic, strong, nullable) NSDate *customEndDate;
@property (nonatomic, assign) BOOL didAutoFocus;

@end

@implementation NXCallSearchResultsViewController

static NSString * const kCellIdentifier = @"NXCallResultCell";

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _results = @[];
        _currentQuery = @"";
        _currentDateFilter = NXCallDateFilterAll;
        _lastNonCustomFilter = NXCallDateFilterAll;
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(nx_historyDidChange)
                                                 name:NXCallHistoryDidChangeNotification
                                               object:nil];

    // Top bar container (safe area aligned)
    _topContainer = [[UIView alloc] init];
    _topContainer.backgroundColor = [UIColor systemBackgroundColor];
    _topContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_topContainer];

    // Row 1: Search pill + Cancel button (symmetric 16pt margins)
    UIView *pillBox = [[UIView alloc] init];
    pillBox.backgroundColor = [UIColor tertiarySystemFillColor];
    pillBox.layer.cornerRadius = 10.0;
    pillBox.layer.cornerCurve = kCACornerCurveContinuous;
    pillBox.translatesAutoresizingMaskIntoConstraints = NO;
    [_topContainer addSubview:pillBox];

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightMedium];
    UIImageView *magIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"magnifyingglass" withConfiguration:cfg]];
    magIcon.tintColor = [UIColor secondaryLabelColor];
    magIcon.contentMode = UIViewContentModeScaleAspectFit;
    magIcon.translatesAutoresizingMaskIntoConstraints = NO;
    [pillBox addSubview:magIcon];

    _searchField = [[UITextField alloc] init];
    _searchField.placeholder = [NXCallHistoryEngine sharedEngine].hasMultipleSIMs
        ? @"姓名、号码、号卡"
        : @"姓名、号码";
    _searchField.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    _searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _searchField.returnKeyType = UIReturnKeySearch;
    _searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    _searchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _searchField.delegate = self;
    _searchField.translatesAutoresizingMaskIntoConstraints = NO;
    [_searchField addTarget:self action:@selector(nx_searchTextChanged) forControlEvents:UIControlEventEditingChanged];
    [pillBox addSubview:_searchField];

    UIButton *cancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [cancelButton setTitle:@"取消" forState:UIControlStateNormal];
    cancelButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    [cancelButton setTitleColor:[UIColor systemBlueColor] forState:UIControlStateNormal];
    cancelButton.translatesAutoresizingMaskIntoConstraints = NO;
    [cancelButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [cancelButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [cancelButton addTarget:self action:@selector(nx_cancelTapped) forControlEvents:UIControlEventTouchUpInside];
    [_topContainer addSubview:cancelButton];

    // Row 2: Date Filter Segmented Control (symmetric 16pt margins)
    _dateFilterControl = [[UISegmentedControl alloc] initWithItems:@[@"全部", @"今天", @"近7天", @"近30天", @"自定义"]];
    _dateFilterControl.selectedSegmentIndex = 0;
    _dateFilterControl.translatesAutoresizingMaskIntoConstraints = NO;
    [_dateFilterControl addTarget:self action:@selector(nx_dateFilterChanged) forControlEvents:UIControlEventValueChanged];
    UITapGestureRecognizer *reselectCustomTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(nx_dateControlTapped:)];
    reselectCustomTap.cancelsTouchesInView = NO;
    [_dateFilterControl addGestureRecognizer:reselectCustomTap];
    [_topContainer addSubview:_dateFilterControl];

    // Row 3: Status bar (symmetric 16pt margins)
    UIView *statusRow = [[UIView alloc] init];
    statusRow.translatesAutoresizingMaskIntoConstraints = NO;
    [_topContainer addSubview:statusRow];

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.hidesWhenStopped = YES;
    _spinner.translatesAutoresizingMaskIntoConstraints = NO;
    [statusRow addSubview:_spinner];

    _statusLabel = [[UILabel alloc] init];
    _statusLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    _statusLabel.textColor = [UIColor secondaryLabelColor];
    _statusLabel.text = @"正在读取通话记录…";
    _statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [statusRow addSubview:_statusLabel];

    _simFilterButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _simFilterButton.translatesAutoresizingMaskIntoConstraints = NO;
    _simFilterButton.showsMenuAsPrimaryAction = YES;
    _simFilterButton.hidden = YES;
    [_simFilterButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_simFilterButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [statusRow addSubview:_simFilterButton];

    _missedButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _missedButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_missedButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_missedButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_missedButton addTarget:self action:@selector(nx_toggleMissedFilter) forControlEvents:UIControlEventTouchUpInside];
    [statusRow addSubview:_missedButton];
    [self nx_updateMissedButtonAppearance];
    [self nx_refreshSIMFilterButton];

    _selectButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_selectButton setTitle:@"选择" forState:UIControlStateNormal];
    _selectButton.titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    [_selectButton setTitleColor:[UIColor systemBlueColor] forState:UIControlStateNormal];
    _selectButton.enabled = NO;
    _selectButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_selectButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_selectButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_selectButton addTarget:self action:@selector(nx_toggleSelectMode) forControlEvents:UIControlEventTouchUpInside];
    [statusRow addSubview:_selectButton];

    // 1px bottom hairline separator
    UIView *separator = [[UIView alloc] init];
    separator.backgroundColor = [UIColor separatorColor];
    separator.translatesAutoresizingMaskIntoConstraints = NO;
    [_topContainer addSubview:separator];
    CGFloat hairline = 1.0 / [UIScreen mainScreen].scale;

    // Results table view
    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _tableView.rowHeight = UITableViewAutomaticDimension;
    _tableView.estimatedRowHeight = 62.0;
    _tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [_tableView registerClass:[NXCallResultCell class] forCellReuseIdentifier:kCellIdentifier];
    [self.view addSubview:_tableView];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_topContainer.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_topContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_topContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

        [pillBox.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8.0],
        [pillBox.leadingAnchor constraintEqualToAnchor:_topContainer.leadingAnchor constant:16.0],
        [pillBox.heightAnchor constraintEqualToConstant:36.0],

        [magIcon.leadingAnchor constraintEqualToAnchor:pillBox.leadingAnchor constant:10.0],
        [magIcon.centerYAnchor constraintEqualToAnchor:pillBox.centerYAnchor],
        [magIcon.widthAnchor constraintEqualToConstant:18.0],
        [magIcon.heightAnchor constraintEqualToConstant:18.0],

        [_searchField.leadingAnchor constraintEqualToAnchor:magIcon.trailingAnchor constant:6.0],
        [_searchField.trailingAnchor constraintEqualToAnchor:pillBox.trailingAnchor constant:-6.0],
        [_searchField.topAnchor constraintEqualToAnchor:pillBox.topAnchor],
        [_searchField.bottomAnchor constraintEqualToAnchor:pillBox.bottomAnchor],

        [cancelButton.leadingAnchor constraintEqualToAnchor:pillBox.trailingAnchor constant:12.0],
        [cancelButton.trailingAnchor constraintEqualToAnchor:_topContainer.trailingAnchor constant:-16.0],
        [cancelButton.centerYAnchor constraintEqualToAnchor:pillBox.centerYAnchor],

        [_dateFilterControl.topAnchor constraintEqualToAnchor:pillBox.bottomAnchor constant:10.0],
        [_dateFilterControl.leadingAnchor constraintEqualToAnchor:_topContainer.leadingAnchor constant:16.0],
        [_dateFilterControl.trailingAnchor constraintEqualToAnchor:_topContainer.trailingAnchor constant:-16.0],

        [statusRow.topAnchor constraintEqualToAnchor:_dateFilterControl.bottomAnchor constant:8.0],
        [statusRow.leadingAnchor constraintEqualToAnchor:_topContainer.leadingAnchor constant:16.0],
        [statusRow.trailingAnchor constraintEqualToAnchor:_topContainer.trailingAnchor constant:-16.0],
        [statusRow.heightAnchor constraintEqualToConstant:24.0],

        [_spinner.leadingAnchor constraintEqualToAnchor:statusRow.leadingAnchor],
        [_spinner.centerYAnchor constraintEqualToAnchor:statusRow.centerYAnchor],
        [_statusLabel.leadingAnchor constraintEqualToAnchor:_spinner.trailingAnchor constant:6.0],
        [_statusLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_simFilterButton.leadingAnchor constant:-6.0],
        [_statusLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_missedButton.leadingAnchor constant:-8.0],
        [_statusLabel.centerYAnchor constraintEqualToAnchor:statusRow.centerYAnchor],
        [_simFilterButton.trailingAnchor constraintEqualToAnchor:_missedButton.leadingAnchor constant:-6.0],
        [_simFilterButton.centerYAnchor constraintEqualToAnchor:statusRow.centerYAnchor],
        [_missedButton.trailingAnchor constraintEqualToAnchor:_selectButton.leadingAnchor constant:-10.0],
        [_missedButton.centerYAnchor constraintEqualToAnchor:statusRow.centerYAnchor],
        [_selectButton.trailingAnchor constraintEqualToAnchor:statusRow.trailingAnchor],
        [_selectButton.centerYAnchor constraintEqualToAnchor:statusRow.centerYAnchor],

        [separator.topAnchor constraintEqualToAnchor:statusRow.bottomAnchor constant:4.0],
        [separator.leadingAnchor constraintEqualToAnchor:_topContainer.leadingAnchor],
        [separator.trailingAnchor constraintEqualToAnchor:_topContainer.trailingAnchor],
        [separator.heightAnchor constraintEqualToConstant:hairline],
        [separator.bottomAnchor constraintEqualToAnchor:_topContainer.bottomAnchor],

        [_tableView.topAnchor constraintEqualToAnchor:_topContainer.bottomAnchor],
        [_tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    _multiSelect = [NXRecentsMultiSelectController controllerForRecentsViewController:self];
    _multiSelect.showsSelectAllButton = YES;
    _multiSelect.adjustsTableBottomInset = YES;
    [_multiSelect attachToTableViewIfNeeded:_tableView];
    __weak typeof(self) weakSelf = self;
    _multiSelect.onDeleteIndexPaths = ^(NSArray<NSIndexPath *> *sortedDescIndexPaths) {
        [weakSelf nx_deleteSelectedIndexPaths:sortedDescIndexPaths];
    };

    [_spinner startAnimating];
}

- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    if (editing) {
        [self.searchField resignFirstResponder];
    }
    [super setEditing:editing animated:animated];
    [self.tableView setEditing:editing animated:animated];
    [self.selectButton setTitle:(editing ? @"完成" : @"选择") forState:UIControlStateNormal];
    self.selectButton.enabled = (editing || self.results.count > 0);
    [self.multiSelect handleEditingChanged:editing animated:animated];
}

- (void)nx_toggleSelectMode {
    [self setEditing:!self.isEditing animated:YES];
}

- (void)nx_toggleMissedFilter {
    self.onlyMissed = !self.onlyMissed;
    [self nx_updateMissedButtonAppearance];
    [self triggerSearch];
}

- (void)nx_updateMissedButtonAppearance {
    UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(3.0, 10.0, 3.0, 10.0);
    UIColor *fg = self.onlyMissed ? [UIColor systemRedColor] : [UIColor secondaryLabelColor];
    UIColor *bg = self.onlyMissed
        ? [[UIColor systemRedColor] colorWithAlphaComponent:0.15]
        : [UIColor tertiarySystemFillColor];
    cfg.attributedTitle = [[NSAttributedString alloc] initWithString:@"未接"
                                                          attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName: fg,
    }];
    cfg.background.backgroundColor = bg;
    self.missedButton.configuration = cfg;
}

- (void)nx_refreshSIMFilterButton {
    NXCallHistoryEngine *engine = [NXCallHistoryEngine sharedEngine];
    NSArray<NXSIMIdentity *> *sims = engine.availableSIMs;
    if (!engine.hasMultipleSIMs || sims.count < 2) {
        self.simFilterButton.hidden = YES;
        self.simFilterButton.menu = nil;
        self.searchField.placeholder = @"姓名、号码";
        return;
    }

    self.simFilterButton.hidden = NO;
    self.searchField.placeholder = @"姓名、号码、号卡";

    NXSIMIdentity *selectedSIM = nil;
    if (self.selectedSIMUUID.length > 0) {
        for (NXSIMIdentity *sim in sims) {
            if ([sim.uuid isEqualToString:self.selectedSIMUUID]) {
                selectedSIM = sim;
                break;
            }
        }
    }

    __weak typeof(self) weakSelf = self;
    NSMutableArray<UIAction *> *actions = [NSMutableArray arrayWithCapacity:sims.count + 1];
    UIAction *allAction = [UIAction actionWithTitle:@"全部号卡"
                                              image:nil
                                         identifier:nil
                                            handler:^(__unused UIAction *action) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.selectedSIMUUID = nil;
        [strongSelf nx_refreshSIMFilterButton];
        [strongSelf triggerSearch];
    }];
    allAction.state = (selectedSIM == nil) ? UIMenuElementStateOn : UIMenuElementStateOff;
    [actions addObject:allAction];

    for (NXSIMIdentity *sim in sims) {
        NSString *title = sim.isActive ? sim.label : [NSString stringWithFormat:@"%@（已移除）", sim.label];
        UIAction *simAction = [UIAction actionWithTitle:title
                                                  image:nil
                                             identifier:nil
                                                handler:^(__unused UIAction *action) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.selectedSIMUUID = sim.uuid;
            [strongSelf nx_refreshSIMFilterButton];
            [strongSelf triggerSearch];
        }];
        simAction.state = (selectedSIM != nil && [selectedSIM.uuid isEqualToString:sim.uuid])
            ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:simAction];
    }
    self.simFilterButton.menu = [UIMenu menuWithTitle:@"" children:actions];

    UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(3.0, 9.0, 3.0, 9.0);
    UIColor *fg = selectedSIM ? [UIColor systemBlueColor] : [UIColor secondaryLabelColor];
    UIColor *bg = selectedSIM
        ? [[UIColor systemBlueColor] colorWithAlphaComponent:0.14]
        : [UIColor tertiarySystemFillColor];
    NSString *btnTitle = selectedSIM ? selectedSIM.label : @"号卡";
    cfg.attributedTitle = [[NSAttributedString alloc] initWithString:btnTitle
                                                          attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName: fg,
    }];
    UIImageSymbolConfiguration *chevCfg = [UIImageSymbolConfiguration configurationWithPointSize:9.0 weight:UIImageSymbolWeightSemibold];
    cfg.image = [UIImage systemImageNamed:@"chevron.down" withConfiguration:chevCfg];
    cfg.imagePlacement = NSDirectionalRectEdgeTrailing;
    cfg.imagePadding = 3.0;
    cfg.baseForegroundColor = fg;
    cfg.background.backgroundColor = bg;
    self.simFilterButton.configuration = cfg;
}

- (void)nx_deleteSelectedIndexPaths:(NSArray<NSIndexPath *> *)sortedDescIndexPaths {
    NSMutableArray<NXCallRecord *> *toDelete = [NSMutableArray arrayWithCapacity:sortedDescIndexPaths.count];
    for (NSIndexPath *ip in sortedDescIndexPaths) {
        if (ip.row >= 0 && (NSUInteger)ip.row < self.results.count) {
            [toDelete addObject:self.results[(NSUInteger)ip.row]];
        }
    }
    if (toDelete.count == 0) {
        [self setEditing:NO animated:YES];
        return;
    }

    __weak typeof(self) weakSelf = self;
    [[NXCallHistoryEngine sharedEngine] deleteRecords:toDelete
                                           completion:^(__unused NSUInteger deletedCount, NSString * _Nullable errorMessage) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf setEditing:NO animated:YES];
        [strongSelf triggerSearch];
        if (errorMessage.length > 0) {
            UIAlertController *errAlert = [UIAlertController alertControllerWithTitle:@"部分删除失败"
                                                                              message:errorMessage
                                                                       preferredStyle:UIAlertControllerStyleAlert];
            [errAlert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [strongSelf presentViewController:errAlert animated:YES completion:nil];
        }
    }];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.didAutoFocus) {
        self.didAutoFocus = YES;
        [self.searchField becomeFirstResponder];
        [self triggerSearch];
    }
}

#pragma mark - Search Actions

- (void)nx_cancelTapped {
    [self.searchField resignFirstResponder];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)nx_searchTextChanged {
    [self triggerSearch];
}

- (void)nx_dateFilterChanged {
    NXCallDateFilter selected = (NXCallDateFilter)self.dateFilterControl.selectedSegmentIndex;
    if (selected == NXCallDateFilterCustom) {
        [self nx_presentCustomDateRangePicker];
        return;
    }
    self.currentDateFilter = selected;
    self.lastNonCustomFilter = selected;
    [self triggerSearch];
}

- (void)nx_dateControlTapped:(UITapGestureRecognizer *)tap {
    if (self.currentDateFilter != NXCallDateFilterCustom) return;
    CGFloat w = self.dateFilterControl.bounds.size.width;
    if (w <= 0) return;
    CGFloat x = [tap locationInView:self.dateFilterControl].x;
    NSInteger segIdx = (NSInteger)(x / (w / (CGFloat)self.dateFilterControl.numberOfSegments));
    if (segIdx == NXCallDateFilterCustom) {
        [self nx_presentCustomDateRangePicker];
    }
}

- (void)nx_presentCustomDateRangePicker {
    [self.searchField resignFirstResponder];

    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDate *today = [NSDate date];
    NSDate *defaultStart = self.customStartDate ?: [cal dateByAddingUnit:NSCalendarUnitDay value:-7 toDate:today options:0];
    NSDate *defaultEnd = self.customEndDate ?: today;

    NXDateRangePickerViewController *pickerVC = [[NXDateRangePickerViewController alloc] init];
    pickerVC.initialStartDate = defaultStart;
    pickerVC.initialEndDate = defaultEnd;

    __weak typeof(self) weakSelf = self;
    pickerVC.onConfirm = ^(NSDate *startDate, NSDate *endDate) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.customStartDate = startDate;
        strongSelf.customEndDate = endDate;
        strongSelf.currentDateFilter = NXCallDateFilterCustom;
        strongSelf.dateFilterControl.selectedSegmentIndex = NXCallDateFilterCustom;
        [strongSelf triggerSearch];
    };
    pickerVC.onCancel = ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!strongSelf.customStartDate || !strongSelf.customEndDate) {
            strongSelf.currentDateFilter = strongSelf.lastNonCustomFilter;
            strongSelf.dateFilterControl.selectedSegmentIndex = strongSelf.lastNonCustomFilter;
        }
    };

    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:pickerVC];
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = nav.sheetPresentationController;
        if (sheet) {
            sheet.detents = @[[UISheetPresentationControllerDetent mediumDetent]];
            sheet.prefersGrabberVisible = YES;
        }
    }
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)resolveDateRangeStart:(NSDate * _Nullable * _Nonnull)outStart
                          end:(NSDate * _Nullable * _Nonnull)outEnd
                        label:(NSString * _Nullable * _Nonnull)outLabel {
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDate *startOfToday = [cal startOfDayForDate:[NSDate date]];

    switch (self.currentDateFilter) {
        case NXCallDateFilterToday:
            *outStart = startOfToday;
            *outEnd = nil;
            *outLabel = nil;
            break;
        case NXCallDateFilterLast7Days:
            *outStart = [cal dateByAddingUnit:NSCalendarUnitDay value:-6 toDate:startOfToday options:0];
            *outEnd = nil;
            *outLabel = nil;
            break;
        case NXCallDateFilterLast30Days:
            *outStart = [cal dateByAddingUnit:NSCalendarUnitDay value:-29 toDate:startOfToday options:0];
            *outEnd = nil;
            *outLabel = nil;
            break;
        case NXCallDateFilterCustom: {
            if (self.customStartDate && self.customEndDate) {
                NSDate *s = [cal startOfDayForDate:self.customStartDate];
                NSDate *eDay = [cal startOfDayForDate:self.customEndDate];
                NSDate *eExclusive = [cal dateByAddingUnit:NSCalendarUnitDay value:1 toDate:eDay options:0];
                *outStart = s;
                *outEnd = eExclusive;

                static NSDateFormatter *shortFmt = nil;
                static dispatch_once_t onceToken;
                dispatch_once(&onceToken, ^{
                    shortFmt = [[NSDateFormatter alloc] init];
                    shortFmt.dateFormat = @"MM/dd";
                });
                *outLabel = [NSString stringWithFormat:@"%@–%@",
                             [shortFmt stringFromDate:self.customStartDate],
                             [shortFmt stringFromDate:self.customEndDate]];
            } else {
                *outStart = nil;
                *outEnd = nil;
                *outLabel = nil;
            }
            break;
        }
        case NXCallDateFilterAll:
        default:
            *outStart = nil;
            *outEnd = nil;
            *outLabel = nil;
            break;
    }
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

- (void)triggerSearch {
    self.currentQuery = self.searchField.text ?: @"";

    NSDate *startDate = nil;
    NSDate *endDate = nil;
    NSString *rangeLabel = nil;
    [self resolveDateRangeStart:&startDate end:&endDate label:&rangeLabel];

    if ([NXCallHistoryEngine sharedEngine].totalCount == 0) {
        [self.spinner startAnimating];
        self.statusLabel.text = @"正在读取全部通话记录…";
    }

    __weak typeof(self) weakSelf = self;
    NXCallSearchScope scope = self.onlyMissed ? NXCallSearchScopeMissed : NXCallSearchScopeAll;
    [[NXCallHistoryEngine sharedEngine] searchWithQuery:self.currentQuery
                                                  scope:scope
                                              startDate:startDate
                                                endDate:endDate
                                                simUUID:self.selectedSIMUUID
                                             completion:^(NSArray<NXCallRecord *> *results, NSUInteger totalCount, NSString *statusText) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf.spinner stopAnimating];
        [strongSelf nx_refreshSIMFilterButton];
        strongSelf.results = results;
        NSString *summary = [NSString stringWithFormat:@"%lu / %lu 条",
                             (unsigned long)results.count,
                             (unsigned long)totalCount];
        strongSelf.statusLabel.text = rangeLabel.length > 0
            ? [NSString stringWithFormat:@"%@ · %@", rangeLabel, summary]
            : summary;
        strongSelf.selectButton.enabled = (results.count > 0 || strongSelf.isEditing);
        [strongSelf.tableView reloadData];
        if (strongSelf.isEditing) {
            [strongSelf.multiSelect handleSelectionChanged];
        }
    }];
}

#pragma mark - Formatting Helpers

+ (NSString *)formatDisplayDate:(nullable NSDate *)date {
    if (!date) return @"";

    NSCalendar *cal = [NSCalendar currentCalendar];
    static NSDateFormatter *timeFmt = nil;
    static NSDateFormatter *thisYearFmt = nil;
    static NSDateFormatter *fullYearFmt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        timeFmt = [[NSDateFormatter alloc] init];
        timeFmt.dateFormat = @"HH:mm";

        thisYearFmt = [[NSDateFormatter alloc] init];
        thisYearFmt.dateFormat = @"MM/dd HH:mm";

        fullYearFmt = [[NSDateFormatter alloc] init];
        fullYearFmt.dateFormat = @"yyyy/MM/dd HH:mm";
    });

    if ([cal isDateInToday:date]) {
        return [NSString stringWithFormat:@"今天 %@", [timeFmt stringFromDate:date]];
    }
    if ([cal isDateInYesterday:date]) {
        return [NSString stringWithFormat:@"昨天 %@", [timeFmt stringFromDate:date]];
    }

    NSInteger nowYear = [cal component:NSCalendarUnitYear fromDate:[NSDate date]];
    NSInteger dateYear = [cal component:NSCalendarUnitYear fromDate:date];
    if (nowYear == dateYear) {
        return [thisYearFmt stringFromDate:date];
    }
    return [fullYearFmt stringFromDate:date];
}

+ (NSAttributedString *)highlightedString:(NSString *)text
                                    query:(NSString *)query
                                baseColor:(UIColor *)baseColor
                                 baseFont:(UIFont *)baseFont {
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:text ?: @""
                                                                             attributes:@{
        NSForegroundColorAttributeName: baseColor,
        NSFontAttributeName: baseFont
    }];
    NSString *trimmed = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0 || text.length == 0) {
        return attr;
    }

    NSArray<NSString *> *tokens = [trimmed componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    UIColor *highlightBg = [[UIColor systemYellowColor] colorWithAlphaComponent:0.35];
    for (NSString *token in tokens) {
        if (token.length == 0) continue;
        BOOL matchedDirect = NO;
        NSRange searchRange = NSMakeRange(0, text.length);
        while (searchRange.location < text.length) {
            NSRange found = [text rangeOfString:token options:NSCaseInsensitiveSearch range:searchRange];
            if (found.location == NSNotFound) {
                break;
            }
            matchedDirect = YES;
            [attr addAttribute:NSBackgroundColorAttributeName value:highlightBg range:found];
            NSUInteger nextLoc = NSMaxRange(found);
            if (nextLoc >= text.length) break;
            searchRange = NSMakeRange(nextLoc, text.length - nextLoc);
        }

        // Support matching formatted phone numbers across spaces/dashes
        if (!matchedDirect) {
            NSString *digitToken = [NXCallRecord normalizeDigits:token];
            if (digitToken.length >= 2) {
                NSMutableString *textDigits = [NSMutableString stringWithCapacity:text.length];
                NSMutableArray<NSNumber *> *origIndices = [NSMutableArray arrayWithCapacity:text.length];
                for (NSUInteger i = 0; i < text.length; i++) {
                    unichar ch = [text characterAtIndex:i];
                    if (ch >= '0' && ch <= '9') {
                        [textDigits appendFormat:@"%C", ch];
                        [origIndices addObject:@(i)];
                    }
                }
                NSRange dFound = [textDigits rangeOfString:digitToken];
                if (dFound.location != NSNotFound && NSMaxRange(dFound) <= origIndices.count) {
                    NSUInteger startIdx = origIndices[dFound.location].unsignedIntegerValue;
                    NSUInteger endIdx = origIndices[NSMaxRange(dFound) - 1].unsignedIntegerValue;
                    if (endIdx >= startIdx && endIdx < text.length) {
                        [attr addAttribute:NSBackgroundColorAttributeName
                                     value:highlightBg
                                     range:NSMakeRange(startIdx, endIdx - startIdx + 1)];
                    }
                }
            }
        }
    }
    return attr;
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.results.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NXCallResultCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellIdentifier forIndexPath:indexPath];
    NXCallRecord *rec = self.results[(NSUInteger)indexPath.row];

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

    NSString *displayTitle = (rec.address.length > 0 && [rec.displayName isEqualToString:rec.address])
        ? [NXCallRecord formatPhoneNumber:rec.address]
        : rec.displayName;
    cell.titleLabel.attributedText = [NXCallSearchResultsViewController highlightedString:displayTitle
                                                                                    query:self.currentQuery
                                                                                baseColor:titleColor
                                                                                 baseFont:cell.titleLabel.font];

    BOOL showSIMBadge = ([NXCallHistoryEngine sharedEngine].hasMultipleSIMs && rec.simShortLabel.length > 0);
    if (showSIMBadge) {
        cell.simBadgeLabel.text = [NSString stringWithFormat:@" %@ ", rec.simShortLabel];
        cell.simBadgeLabel.hidden = NO;
    } else {
        cell.simBadgeLabel.text = nil;
        cell.simBadgeLabel.hidden = YES;
    }

    NSMutableArray<NSString *> *subParts = [NSMutableArray array];
    if (rec.address.length > 0 && ![rec.address isEqualToString:rec.displayName]) {
        [subParts addObject:[NXCallRecord formatPhoneNumber:rec.address]];
    }
    if (rec.location.length > 0) {
        [subParts addObject:rec.location];
    }
    NSString *svc = [rec serviceDisplayName];
    if (svc.length > 0 && ![svc isEqualToString:@"语音"] && ![svc isEqualToString:@"电话"]) {
        [subParts addObject:svc];
    }
    [subParts addObject:[rec formattedDuration]];
    NSString *subText = [subParts componentsJoinedByString:@" · "];
    cell.subtitleLabel.attributedText = [NXCallSearchResultsViewController highlightedString:subText
                                                                                       query:self.currentQuery
                                                                                   baseColor:[UIColor secondaryLabelColor]
                                                                                    baseFont:cell.subtitleLabel.font];

    cell.dateLabel.text = [NXCallSearchResultsViewController formatDisplayDate:rec.date];
    return cell;
}

#pragma mark - Actions & Navigation

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)nx_historyDidChange {
    [self triggerSearch];
}

- (void)dialRecord:(NXCallRecord *)rec {
    [NXCallActionPresenter dialAddress:rec.address isVideo:rec.isVideo];
}

- (void)openNativeDetailForRecord:(NXCallRecord *)rec {
    if (!rec) return;
    [self.searchField resignFirstResponder];

    CNContactStore *store = [[CNContactStore alloc] init];
    CNContact *contact = nil;
    if (rec.contactIdentifier.length > 0 &&
        [CNContactStore authorizationStatusForEntityType:CNEntityTypeContacts] == CNAuthorizationStatusAuthorized) {
        NSError *error = nil;
        NSArray<id<CNKeyDescriptor>> *keys = @[[CNContactViewController descriptorForRequiredKeys]];
        contact = [store unifiedContactWithIdentifier:rec.contactIdentifier keysToFetch:keys error:&error];
    }

    CNContactViewController *cvc = nil;
    if (contact) {
        cvc = [CNContactViewController viewControllerForContact:contact];
    } else {
        CNMutableContact *unknown = [[CNMutableContact alloc] init];
        if (rec.address.length > 0) {
            NSString *label = rec.location.length > 0 ? rec.location : CNLabelPhoneNumberMain;
            CNPhoneNumber *phone = [CNPhoneNumber phoneNumberWithStringValue:rec.address];
            unknown.phoneNumbers = @[[CNLabeledValue labeledValueWithLabel:label value:phone]];
        }
        if (rec.displayName.length > 0 &&
            ![rec.displayName isEqualToString:rec.address] &&
            ![rec.displayName isEqualToString:@"未知号码"]) {
            unknown.organizationName = rec.displayName;
        }
        cvc = [CNContactViewController viewControllerForUnknownContact:unknown];
    }

    cvc.contactStore = store;
    cvc.allowsEditing = YES;
    cvc.allowsActions = YES;

    if ([cvc respondsToSelector:@selector(setContactHeaderViewController:)]) {
        NXContactCallHeaderViewController *headerVC = [[NXContactCallHeaderViewController alloc] initWithSeedRecord:rec];
        __weak typeof(self) weakSelf = self;
        headerVC.onHistoryChanged = ^{
            [weakSelf triggerSearch];
        };
        cvc.contactHeaderViewController = headerVC;
    }

    cvc.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                         target:self
                                                                                         action:@selector(nx_dismissPresentedVC)];

    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:cvc];
    nav.modalPresentationStyle = UIModalPresentationAutomatic;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)nx_dismissPresentedVC {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)confirmDeleteAllRecordsForRecord:(NXCallRecord *)rec {
    if (rec.address.length == 0) return;
    __weak typeof(self) weakSelf = self;
    [NXCallActionPresenter presentDeleteConfirmationFromViewController:self
                                                               address:rec.address
                                                             onDeleted:^(__unused NSUInteger deletedCount) {
        [weakSelf triggerSearch];
    }];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.isEditing) {
        [self.multiSelect handleSelectionChanged];
        return;
    }
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NXCallRecord *rec = self.results[(NSUInteger)indexPath.row];
    [self dialRecord:rec];
}

- (void)tableView:(UITableView *)tableView didDeselectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.isEditing) {
        [self.multiSelect handleSelectionChanged];
    }
}

- (BOOL)tableView:(UITableView *)tableView shouldBeginMultipleSelectionInteractionAtIndexPath:(NSIndexPath *)indexPath {
    return self.results.count > 0;
}

- (void)tableView:(UITableView *)tableView didBeginMultipleSelectionInteractionAtIndexPath:(NSIndexPath *)indexPath {
    if (!self.isEditing) {
        [self setEditing:YES animated:YES];
    }
    [self.multiSelect handleSelectionChanged];
}

- (void)tableViewDidEndMultipleSelectionInteraction:(UITableView *)tableView {
    [self.multiSelect handleSelectionChanged];
}

- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)indexPath {
    NXCallRecord *rec = self.results[(NSUInteger)indexPath.row];
    [self openNativeDetailForRecord:rec];
}

- (nullable UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    NXCallRecord *rec = self.results[(NSUInteger)indexPath.row];
    __weak typeof(self) weakSelf = self;

    NSMutableArray<UIContextualAction *> *actions = [NSMutableArray array];

    if (rec.address.length > 0) {
        UIContextualAction *deleteAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                                   title:@"删该号全部"
                                                                                 handler:^(__unused UIContextualAction *action, __unused UIView *sourceView, void (^completionHandler)(BOOL)) {
            [weakSelf confirmDeleteAllRecordsForRecord:rec];
            completionHandler(YES);
        }];
        deleteAction.image = [UIImage systemImageNamed:@"trash.fill"];
        [actions addObject:deleteAction];
    }

    UIContextualAction *detailAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                               title:@"详情"
                                                                             handler:^(__unused UIContextualAction *action, __unused UIView *sourceView, void (^completionHandler)(BOOL)) {
        [weakSelf openNativeDetailForRecord:rec];
        completionHandler(YES);
    }];
    detailAction.backgroundColor = [UIColor systemBlueColor];
    detailAction.image = [UIImage systemImageNamed:@"info.circle.fill"];
    [actions addObject:detailAction];

    UISwipeActionsConfiguration *config = [UISwipeActionsConfiguration configurationWithActions:actions];
    config.performsFirstActionWithFullSwipe = NO;
    return config;
}

@end
