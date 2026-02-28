#import "NXCallResultCell.h"
#import "NXCallRecord.h"
#import "NXCallUtils.h"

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

        _simBadgeLabel = NXMakeSIMBadgeLabel();

        _subtitleLabel = [[UILabel alloc] init];
        _subtitleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        _subtitleLabel.textColor = [UIColor secondaryLabelColor];
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;

        UIStackView *subtitleStack = [[UIStackView alloc] initWithArrangedSubviews:@[_simBadgeLabel, _subtitleLabel]];
        subtitleStack.axis = UILayoutConstraintAxisHorizontal;
        subtitleStack.alignment = UIStackViewAlignmentCenter;
        subtitleStack.spacing = 5.0;
        subtitleStack.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:subtitleStack];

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

            [_simBadgeLabel.heightAnchor constraintEqualToConstant:15.0],
            [_simBadgeLabel.widthAnchor constraintGreaterThanOrEqualToConstant:16.0],

            [subtitleStack.leadingAnchor constraintEqualToAnchor:_titleLabel.leadingAnchor],
            [subtitleStack.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:3],
            [subtitleStack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8],
            [subtitleStack.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-10]
        ]];
    }
    return self;
}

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
        return [NSString stringWithFormat:NXLoc(@"今天 %@", @"Today %@"), [timeFmt stringFromDate:date]];
    }
    if ([cal isDateInYesterday:date]) {
        return [NSString stringWithFormat:NXLoc(@"昨天 %@", @"Yesterday %@"), [timeFmt stringFromDate:date]];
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

- (void)configureWithRecord:(NXCallRecord *)record
                      query:(NSString *)query
               showSIMBadge:(BOOL)showSIMBadge {
    NSString *symbolName = @"phone.arrow.down.left";
    UIColor *iconColor = [UIColor secondaryLabelColor];
    UIColor *titleColor = [UIColor labelColor];

    if (record.direction == NXCallDirectionOutgoing) {
        symbolName = record.isVideo ? @"video.fill" : @"phone.arrow.up.right";
    } else if (record.direction == NXCallDirectionMissed) {
        symbolName = record.isVideo ? @"video.slash.fill" : @"phone.down.fill";
        iconColor = [UIColor systemRedColor];
        titleColor = [UIColor systemRedColor];
    } else {
        symbolName = record.isVideo ? @"video" : @"phone.arrow.down.left";
    }

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightMedium];
    self.iconView.image = [UIImage systemImageNamed:symbolName withConfiguration:cfg];
    self.iconView.tintColor = iconColor;

    NSString *displayTitle = (record.address.length > 0 && [record.displayName isEqualToString:record.address])
        ? [NXCallRecord formatPhoneNumber:record.address]
        : record.displayName;
    self.titleLabel.attributedText = [NXCallResultCell highlightedString:displayTitle
                                                                   query:query
                                                               baseColor:titleColor
                                                                baseFont:self.titleLabel.font];

    if (showSIMBadge && record.simShortLabel.length > 0) {
        self.simBadgeLabel.text = [NSString stringWithFormat:@" %@ ", record.simShortLabel];
        self.simBadgeLabel.hidden = NO;
    } else {
        self.simBadgeLabel.text = nil;
        self.simBadgeLabel.hidden = YES;
    }

    NSMutableArray<NSString *> *subParts = [NSMutableArray array];
    if (record.address.length > 0 && ![record.address isEqualToString:record.displayName]) {
        [subParts addObject:[NXCallRecord formatPhoneNumber:record.address]];
    }
    if (record.location.length > 0) {
        [subParts addObject:record.location];
    }
    if (![record isStandardVoiceService]) {
        NSString *svc = [record serviceDisplayName];
        if (svc.length > 0) {
            [subParts addObject:svc];
        }
    }
    [subParts addObject:[record formattedDuration]];
    NSString *subText = [subParts componentsJoinedByString:@" · "];
    self.subtitleLabel.attributedText = [NXCallResultCell highlightedString:subText
                                                                      query:query
                                                                  baseColor:[UIColor secondaryLabelColor]
                                                                   baseFont:self.subtitleLabel.font];

    self.dateLabel.text = [NXCallResultCell formatDisplayDate:record.date];
}

@end
