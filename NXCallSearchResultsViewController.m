#import "NXCallSearchResultsViewController.h"
#import "NXCallPeerHistoryViewController.h"
#import "NXCallHistoryEngine.h"
#import "NXCallActionPresenter.h"
#import <Contacts/Contacts.h>
#import <ContactsUI/ContactsUI.h>

#pragma mark - NXCallSearchHeaderView

@interface NXCallSearchHeaderView ()
@property (nonatomic, strong) UIControl *pillControl;
@end

@implementation NXCallSearchHeaderView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];

        _pillControl = [[UIControl alloc] init];
        _pillControl.backgroundColor = [UIColor tertiarySystemFillColor];
        _pillControl.layer.cornerRadius = 10.0;
        _pillControl.layer.cornerCurve = kCACornerCurveContinuous;
        _pillControl.translatesAutoresizingMaskIntoConstraints = NO;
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
        placeholderLabel.text = @"搜索通话记录";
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

#pragma mark - NXCallResultCell

@interface NXCallResultCell : UITableViewCell

@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *dateLabel;

@end

@implementation NXCallResultCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.accessoryType = UITableViewCellAccessoryDetailButton;

        _iconView = [[UIImageView alloc] init];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_iconView];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] init];
        _subtitleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        _subtitleLabel.textColor = [UIColor secondaryLabelColor];
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_subtitleLabel];

        _dateLabel = [[UILabel alloc] init];
        _dateLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        _dateLabel.textColor = [UIColor secondaryLabelColor];
        _dateLabel.textAlignment = NSTextAlignmentRight;
        _dateLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [_dateLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_dateLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [self.contentView addSubview:_dateLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_iconView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_iconView.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_iconView.widthAnchor constraintEqualToConstant:20],
            [_iconView.heightAnchor constraintEqualToConstant:20],

            [_dateLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8],
            [_dateLabel.centerYAnchor constraintEqualToAnchor:_titleLabel.centerYAnchor],

            [_titleLabel.leadingAnchor constraintEqualToAnchor:_iconView.trailingAnchor constant:12],
            [_titleLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:10],
            [_titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_dateLabel.leadingAnchor constant:-8],

            [_subtitleLabel.leadingAnchor constraintEqualToAnchor:_titleLabel.leadingAnchor],
            [_subtitleLabel.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:3],
            [_subtitleLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8],
            [_subtitleLabel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-10]
        ]];
    }
    return self;
}

@end

#pragma mark - NXCallSearchResultsViewController

@interface NXCallSearchResultsViewController ()

@property (nonatomic, strong) UIView *topContainer;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) UISegmentedControl *scopeControl;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UITableView *tableView;

@property (nonatomic, copy) NSArray<NXCallRecord *> *results;
@property (nonatomic, copy) NSString *currentQuery;
@property (nonatomic, assign) NXCallSearchScope currentScope;
@property (nonatomic, assign) BOOL didAutoFocus;

@end

@implementation NXCallSearchResultsViewController

static NSString * const kCellIdentifier = @"NXCallResultCell";

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _results = @[];
        _currentQuery = @"";
        _currentScope = NXCallSearchScopeAll;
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
    _searchField.placeholder = @"搜索通话记录";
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

    // Row 2: Scope Segmented Control (symmetric 16pt margins)
    _scopeControl = [[UISegmentedControl alloc] initWithItems:@[@"全部", @"未接", @"呼出", @"呼入"]];
    _scopeControl.selectedSegmentIndex = 0;
    _scopeControl.translatesAutoresizingMaskIntoConstraints = NO;
    [_scopeControl addTarget:self action:@selector(nx_scopeChanged) forControlEvents:UIControlEventValueChanged];
    [_topContainer addSubview:_scopeControl];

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

        [_scopeControl.topAnchor constraintEqualToAnchor:pillBox.bottomAnchor constant:10.0],
        [_scopeControl.leadingAnchor constraintEqualToAnchor:_topContainer.leadingAnchor constant:16.0],
        [_scopeControl.trailingAnchor constraintEqualToAnchor:_topContainer.trailingAnchor constant:-16.0],

        [statusRow.topAnchor constraintEqualToAnchor:_scopeControl.bottomAnchor constant:8.0],
        [statusRow.leadingAnchor constraintEqualToAnchor:_topContainer.leadingAnchor constant:16.0],
        [statusRow.trailingAnchor constraintEqualToAnchor:_topContainer.trailingAnchor constant:-16.0],
        [statusRow.heightAnchor constraintEqualToConstant:24.0],

        [_spinner.leadingAnchor constraintEqualToAnchor:statusRow.leadingAnchor],
        [_spinner.centerYAnchor constraintEqualToAnchor:statusRow.centerYAnchor],
        [_statusLabel.leadingAnchor constraintEqualToAnchor:_spinner.trailingAnchor constant:6.0],
        [_statusLabel.trailingAnchor constraintEqualToAnchor:statusRow.trailingAnchor],
        [_statusLabel.centerYAnchor constraintEqualToAnchor:statusRow.centerYAnchor],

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

    [_spinner startAnimating];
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

- (void)nx_scopeChanged {
    [self triggerSearch];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

- (void)triggerSearch {
    self.currentQuery = self.searchField.text ?: @"";
    NSInteger idx = self.scopeControl.selectedSegmentIndex;
    self.currentScope = (idx >= 0 && idx <= NXCallSearchScopeIncoming) ? (NXCallSearchScope)idx : NXCallSearchScopeAll;

    if ([NXCallHistoryEngine sharedEngine].totalCount == 0) {
        [self.spinner startAnimating];
        self.statusLabel.text = @"正在读取全部通话记录…";
    }

    __weak typeof(self) weakSelf = self;
    [[NXCallHistoryEngine sharedEngine] searchWithQuery:self.currentQuery
                                                  scope:self.currentScope
                                             completion:^(NSArray<NXCallRecord *> *results, NSUInteger totalCount, NSString *statusText) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf.spinner stopAnimating];
        strongSelf.results = results;
        strongSelf.statusLabel.text = statusText ?: @"";
        [strongSelf.tableView reloadData];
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
        NSRange searchRange = NSMakeRange(0, text.length);
        while (searchRange.location < text.length) {
            NSRange found = [text rangeOfString:token options:NSCaseInsensitiveSearch range:searchRange];
            if (found.location == NSNotFound) {
                break;
            }
            [attr addAttribute:NSBackgroundColorAttributeName value:highlightBg range:found];
            NSUInteger nextLoc = NSMaxRange(found);
            if (nextLoc >= text.length) break;
            searchRange = NSMakeRange(nextLoc, text.length - nextLoc);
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

    cell.titleLabel.attributedText = [NXCallSearchResultsViewController highlightedString:rec.displayName
                                                                                    query:self.currentQuery
                                                                                baseColor:titleColor
                                                                                 baseFont:cell.titleLabel.font];

    NSMutableArray<NSString *> *subParts = [NSMutableArray array];
    if (rec.address.length > 0 && ![rec.address isEqualToString:rec.displayName]) {
        [subParts addObject:rec.address];
    }
    if (rec.location.length > 0) {
        [subParts addObject:rec.location];
    }
    [subParts addObject:[rec serviceDisplayName]];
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

- (void)openPeerHistoryForRecord:(NXCallRecord *)rec {
    NXCallPeerHistoryViewController *vc = [[NXCallPeerHistoryViewController alloc] initWithSeedRecord:rec];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationAutomatic;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)openContactForRecord:(NXCallRecord *)rec {
    if (rec.contactIdentifier.length == 0) return;
    CNContactStore *store = [[CNContactStore alloc] init];
    NSError *error = nil;
    NSArray<id<CNKeyDescriptor>> *keys = @[[CNContactViewController descriptorForRequiredKeys]];
    CNContact *contact = [store unifiedContactWithIdentifier:rec.contactIdentifier keysToFetch:keys error:&error];
    if (!contact) return;

    CNContactViewController *cvc = [CNContactViewController viewControllerForContact:contact];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:cvc];
    cvc.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                         target:self
                                                                                         action:@selector(nx_dismissPresentedVC)];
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
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NXCallRecord *rec = self.results[(NSUInteger)indexPath.row];
    [self dialRecord:rec];
}

- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)indexPath {
    NXCallRecord *rec = self.results[(NSUInteger)indexPath.row];
    __weak typeof(self) weakSelf = self;

    UIAlertAction *historyAction = [UIAlertAction actionWithTitle:@"查看全部往来记录"
                                                            style:UIAlertActionStyleDefault
                                                          handler:^(__unused UIAlertAction *action) {
        [weakSelf openPeerHistoryForRecord:rec];
    }];

    NSMutableArray<UIAlertAction *> *trailingActions = [NSMutableArray array];
    if (rec.contactIdentifier.length > 0) {
        [trailingActions addObject:[UIAlertAction actionWithTitle:@"查看联系人"
                                                            style:UIAlertActionStyleDefault
                                                          handler:^(__unused UIAlertAction *action) {
            [weakSelf openContactForRecord:rec];
        }]];
    }

    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    [NXCallActionPresenter presentRecordDetailSheetFromViewController:self
                                                               record:rec
                                                                title:rec.displayName
                                                           sourceView:cell
                                                       leadingActions:@[historyAction]
                                                      trailingActions:trailingActions
                                                            onDeleted:^(__unused NSUInteger deletedCount) {
        [weakSelf triggerSearch];
    }];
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

    UIContextualAction *historyAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                                title:@"往来记录"
                                                                              handler:^(__unused UIContextualAction *action, __unused UIView *sourceView, void (^completionHandler)(BOOL)) {
        [weakSelf openPeerHistoryForRecord:rec];
        completionHandler(YES);
    }];
    historyAction.backgroundColor = [UIColor systemBlueColor];
    historyAction.image = [UIImage systemImageNamed:@"clock.arrow.circlepath"];
    [actions addObject:historyAction];

    UISwipeActionsConfiguration *config = [UISwipeActionsConfiguration configurationWithActions:actions];
    config.performsFirstActionWithFullSwipe = NO;
    return config;
}

@end
