#import "NXDateRangePickerViewController.h"
#import "NXCallUtils.h"
#import <QuartzCore/QuartzCore.h>

@implementation NXDateRangePickerViewController {
    UIDatePicker *_startPicker;
    UIDatePicker *_endPicker;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = NXLoc(@"日期范围", @"Date Range");
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:NXLoc(@"取消", @"Cancel")
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(handleCancel)];
    self.navigationItem.leftBarButtonItem.accessibilityIdentifier = @"callsearch.dateRange.cancel";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:NXLoc(@"确定", @"Apply")
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self
                                                                             action:@selector(handleConfirm)];
    self.navigationItem.rightBarButtonItem.accessibilityIdentifier = @"callsearch.dateRange.apply";

    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 12.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:card];

    _startPicker = [self makeDatePickerWithDate:self.initialStartDate];
    _startPicker.accessibilityIdentifier = @"callsearch.dateRange.startPicker";
    _startPicker.accessibilityLabel = NXLoc(@"开始日期", @"Start Date");
    _endPicker = [self makeDatePickerWithDate:self.initialEndDate];
    _endPicker.accessibilityIdentifier = @"callsearch.dateRange.endPicker";
    _endPicker.accessibilityLabel = NXLoc(@"结束日期", @"End Date");

    UIView *row1 = [self makeRowWithTitle:NXLoc(@"开始日期", @"Start Date") picker:_startPicker];
    UIView *row2 = [self makeRowWithTitle:NXLoc(@"结束日期", @"End Date") picker:_endPicker];

    UIView *sep = [[UIView alloc] init];
    sep.backgroundColor = [UIColor separatorColor];
    sep.translatesAutoresizingMaskIntoConstraints = NO;

    [card addSubview:row1];
    [card addSubview:sep];
    [card addSubview:row2];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16.0],
        [card.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16.0],
        [card.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16.0],

        [row1.topAnchor constraintEqualToAnchor:card.topAnchor],
        [row1.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [row1.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [row1.heightAnchor constraintEqualToConstant:52.0],

        [sep.topAnchor constraintEqualToAnchor:row1.bottomAnchor],
        [sep.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16.0],
        [sep.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [sep.heightAnchor constraintEqualToConstant:1.0 / [UIScreen mainScreen].scale],

        [row2.topAnchor constraintEqualToAnchor:sep.bottomAnchor],
        [row2.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [row2.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [row2.heightAnchor constraintEqualToConstant:52.0],
        [row2.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
    ]];
}

- (UIDatePicker *)makeDatePickerWithDate:(NSDate *)date {
    UIDatePicker *picker = [[UIDatePicker alloc] init];
    picker.datePickerMode = UIDatePickerModeDate;
    picker.preferredDatePickerStyle = UIDatePickerStyleCompact;
    picker.locale = [NSLocale currentLocale];
    picker.maximumDate = [NSDate date];
    if (date) picker.date = date;
    picker.translatesAutoresizingMaskIntoConstraints = NO;
    return picker;
}

- (UIView *)makeRowWithTitle:(NSString *)title picker:(UIDatePicker *)picker {
    UIView *row = [[UIView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *label = [[UILabel alloc] init];
    label.text = title;
    label.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    label.textColor = [UIColor labelColor];
    label.translatesAutoresizingMaskIntoConstraints = NO;

    [row addSubview:label];
    [row addSubview:picker];

    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16.0],
        [label.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [picker.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16.0],
        [picker.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
    ]];
    return row;
}

- (void)handleCancel {
    [self dismissViewControllerAnimated:YES completion:^{
        if (self.onCancel) self.onCancel();
    }];
}

- (void)handleConfirm {
    NSDate *start = _startPicker.date;
    NSDate *end = _endPicker.date;
    if ([start compare:end] == NSOrderedDescending) {
        NSDate *tmp = start;
        start = end;
        end = tmp;
    }
    [self dismissViewControllerAnimated:YES completion:^{
        if (self.onConfirm) self.onConfirm(start, end);
    }];
}

@end

