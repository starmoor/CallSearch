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
    return NXFormatRelativeCallDate(date, NO);
}

+ (UIImage *)cachedIconForDirection:(NXCallDirection)direction isVideo:(BOOL)isVideo {
    static UIImage *icons[6];
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightMedium];
        icons[0] = [UIImage systemImageNamed:@"phone.arrow.down.left" withConfiguration:cfg];
        icons[1] = [UIImage systemImageNamed:@"video" withConfiguration:cfg];
        icons[2] = [UIImage systemImageNamed:@"phone.arrow.up.right" withConfiguration:cfg];
        icons[3] = [UIImage systemImageNamed:@"video.fill" withConfiguration:cfg];
        icons[4] = [UIImage systemImageNamed:@"phone.down.fill" withConfiguration:cfg];
        icons[5] = [UIImage systemImageNamed:@"video.slash.fill" withConfiguration:cfg];
    });
    NSUInteger base = 0;
    if (direction == NXCallDirectionOutgoing) base = 2;
    else if (direction == NXCallDirectionMissed) base = 4;
    return icons[base + (isVideo ? 1 : 0)];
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
    BOOL isMissed = (record.direction == NXCallDirectionMissed);
    UIColor *iconColor = isMissed ? [UIColor systemRedColor] : [UIColor secondaryLabelColor];
    UIColor *titleColor = isMissed ? [UIColor systemRedColor] : [UIColor labelColor];

    self.iconView.image = [NXCallResultCell cachedIconForDirection:record.direction isVideo:record.isVideo];
    self.iconView.tintColor = iconColor;

    BOOL hasQuery = (query.length > 0);
    NSString *displayTitle = (record.address.length > 0 && [record.displayName isEqualToString:record.address])
        ? [NXCallRecord formatPhoneNumber:record.address]
        : record.displayName;
    if (hasQuery) {
        self.titleLabel.attributedText = [NXCallResultCell highlightedString:displayTitle
                                                                       query:query
                                                                   baseColor:titleColor
                                                                    baseFont:self.titleLabel.font];
    } else {
        self.titleLabel.textColor = titleColor;
        self.titleLabel.text = displayTitle;
    }

    if (showSIMBadge && record.simShortLabel.length > 0) {
        self.simBadgeLabel.text = [NSString stringWithFormat:@" %@ ", record.simShortLabel];
        self.simBadgeLabel.hidden = NO;
    } else {
        self.simBadgeLabel.text = nil;
        self.simBadgeLabel.hidden = YES;
    }

    NSMutableArray<NSString *> *subParts = [NSMutableArray arrayWithCapacity:4];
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
    if (hasQuery) {
        self.subtitleLabel.attributedText = [NXCallResultCell highlightedString:subText
                                                                          query:query
                                                                      baseColor:[UIColor secondaryLabelColor]
                                                                       baseFont:self.subtitleLabel.font];
    } else {
        self.subtitleLabel.textColor = [UIColor secondaryLabelColor];
        self.subtitleLabel.text = subText;
    }

    self.dateLabel.text = [NXCallResultCell formatDisplayDate:record.date];
}

@end
