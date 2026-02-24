#import "NXContactCallHeaderViewController.h"
#import "NXInlineHistoryCardView.h"
#import "NXCallHistoryEngine.h"
#import "NXCallActionPresenter.h"
#import "NXCallUtils.h"

@interface NXContactCallHeaderViewController ()
@property (nonatomic, strong) NXCallRecord *seedRecord;
@property (nonatomic, strong) NXInlineHistoryCardView *cardView;
@property (nonatomic, copy) NSArray<NXCallRecord *> *records;
@property (nonatomic, strong) NSLayoutConstraint *cardLeadingConstraint;
@property (nonatomic, strong) NSLayoutConstraint *cardTrailingConstraint;
@end

@implementation NXContactCallHeaderViewController

- (instancetype)initWithSeedRecord:(NXCallRecord *)record {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _seedRecord = record;
        _records = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];

    _cardView = [[NXInlineHistoryCardView alloc] initWithFrame:CGRectZero];
    _cardView.translatesAutoresizingMaskIntoConstraints = NO;
    [_cardView showLoading];
    [self.view addSubview:_cardView];

    _cardLeadingConstraint = [_cardView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:0.0];
    _cardTrailingConstraint = [_cardView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:0.0];

    [NSLayoutConstraint activateConstraints:@[
        [_cardView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        _cardLeadingConstraint,
        _cardTrailingConstraint,
        [_cardView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    __weak typeof(self) weakSelf = self;
    _cardView.onHeightChanged = ^(BOOL animated) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        NXSyncEnclosingTableHeight(strongSelf, animated);
    };
    _cardView.onSelectRecord = ^(NXCallRecord *record, UIView *sourceView) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf presentRecordDetail:record sourceView:sourceView];
    };
    _cardView.onDeleteTapped = ^(UIView *sourceView) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        UIViewController *presenter = strongSelf.parentViewController ?: strongSelf;
        NXPresentDeleteAddressPicker(presenter, strongSelf.records, sourceView, ^(__unused NSUInteger deletedCount) {
            [weakSelf notifyHistoryChanged];
        });
    };

    [self reloadHistory];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self updateEmbeddedAppearance];
    NXSyncEnclosingTableHeight(self, NO);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateEmbeddedAppearance];
}

- (void)updateEmbeddedAppearance {
    BOOL inOpaqueCell = NXIsInOpaqueTableCell(self.view);
    self.cardView.embeddedInCardCell = inOpaqueCell;
    CGFloat inset = inOpaqueCell ? 0.0 : 16.0;
    if (fabs(self.cardLeadingConstraint.constant - inset) > 0.5) {
        self.cardLeadingConstraint.constant = inset;
        self.cardTrailingConstraint.constant = -inset;
    }
}

- (void)reloadHistory {
    if (!self.seedRecord) return;
    __weak typeof(self) weakSelf = self;
    [[NXCallHistoryEngine sharedEngine] fetchHistoryForRecord:self.seedRecord
                                                        scope:NXCallSearchScopeAll
                                                   completion:^(NSArray<NXCallRecord *> *records, NXCallPeerStats *stats) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.records = records ?: @[];
        [strongSelf updateEmbeddedAppearance];
        [strongSelf.cardView updateWithRecords:strongSelf.records stats:stats];
    }];
}

- (void)notifyHistoryChanged {
    [self reloadHistory];
    if (self.onHistoryChanged) {
        self.onHistoryChanged();
    }
}

- (void)presentRecordDetail:(NXCallRecord *)record sourceView:(UIView *)sourceView {
    UIViewController *presenter = self.parentViewController ?: self;
    __weak typeof(self) weakSelf = self;
    [NXCallActionPresenter presentRecordDetailSheetFromViewController:presenter
                                                               record:record
                                                                title:nil
                                                           sourceView:sourceView
                                                       leadingActions:nil
                                                      trailingActions:nil
                                                            onDeleted:^(__unused NSUInteger deletedCount) {
        [weakSelf notifyHistoryChanged];
    }];
}

@end
