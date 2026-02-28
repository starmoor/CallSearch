#import "NXCallResultCell.h"
#import "NXCallRecord.h"
#import "NXCallUtils.h"

@implementation NXCallResultCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.accessoryType = UITableViewCellAccessoryDetailButton;
        self.accessibilityIdentifier = @"callsearch.search.resultCell";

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

+ (void)cachedTokensForQuery:(NSString *)query
                   outTokens:(NSArray<NSString *> * _Nonnull * _Nonnull)outTokens
              outDigitTokens:(NSArray<NSString *> * _Nonnull * _Nonnull)outDigitTokens {
    static NSString *cachedQuery = nil;
    static NSArray<NSString *> *cachedTokens = nil;
    static NSArray<NSString *> *cachedDigitTokens = nil;

    if (cachedQuery && [cachedQuery isEqualToString:query]) {
        *outTokens = cachedTokens;
        *outDigitTokens = cachedDigitTokens;
        return;
    }

    NSString *trimmed = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        cachedQuery = [query copy];
        cachedTokens = @[];
        cachedDigitTokens = @[];
        *outTokens = cachedTokens;
        *outDigitTokens = cachedDigitTokens;
        return;
    }

    NSArray<NSString *> *rawTokens = [trimmed componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray<NSString *> *tokens = [NSMutableArray arrayWithCapacity:rawTokens.count];
    NSMutableArray<NSString *> *digitTokens = [NSMutableArray arrayWithCapacity:rawTokens.count];
    for (NSString *token in rawTokens) {
        if (token.length > 0) {
            [tokens addObject:token];
            [digitTokens addObject:[NXCallRecord normalizeDigits:token]];
        }
    }

    cachedQuery = [query copy];
    cachedTokens = [tokens copy];
    cachedDigitTokens = [digitTokens copy];
    *outTokens = cachedTokens;
    *outDigitTokens = cachedDigitTokens;
}

+ (nullable NSAttributedString *)highlightedStringIfMatched:(NSString *)text
                                                     tokens:(NSArray<NSString *> *)tokens
                                                digitTokens:(NSArray<NSString *> *)digitTokens
                                                  baseColor:(UIColor *)baseColor
                                                   baseFont:(UIFont *)baseFont {
    if (tokens.count == 0 || text.length == 0) {
        return nil;
    }

    NSMutableAttributedString *attr = nil;
    UIColor *highlightBg = nil;
    NSString *textDigits = nil;
    NSUInteger *origIndices = NULL;
    NSUInteger digitCount = 0;

    for (NSUInteger t = 0; t < tokens.count; t++) {
        NSString *token = tokens[t];
        BOOL matchedDirect = NO;
        NSRange searchRange = NSMakeRange(0, text.length);
        while (searchRange.location < text.length) {
            NSRange found = [text rangeOfString:token options:NSCaseInsensitiveSearch range:searchRange];
            if (found.location == NSNotFound) {
                break;
            }
            matchedDirect = YES;
            if (!attr) {
                attr = [[NSMutableAttributedString alloc] initWithString:text
                                                              attributes:@{
                    NSForegroundColorAttributeName: baseColor,
                    NSFontAttributeName: baseFont
                }];
                highlightBg = [[UIColor systemYellowColor] colorWithAlphaComponent:0.35];
            }
            [attr addAttribute:NSBackgroundColorAttributeName value:highlightBg range:found];
            NSUInteger nextLoc = NSMaxRange(found);
            if (nextLoc >= text.length) break;
            searchRange = NSMakeRange(nextLoc, text.length - nextLoc);
        }

        // Support matching formatted phone numbers across spaces/dashes
        if (!matchedDirect) {
            NSString *digitToken = digitTokens[t];
            if (digitToken.length >= 2) {
                if (!textDigits) {
                    NSUInteger len = text.length;
                    NSMutableString *buf = [NSMutableString stringWithCapacity:len];
                    origIndices = (NSUInteger *)malloc(len * sizeof(NSUInteger));
                    if (origIndices) {
                        for (NSUInteger i = 0; i < len; i++) {
                            unichar ch = [text characterAtIndex:i];
                            if (ch >= '0' && ch <= '9') {
                                [buf appendFormat:@"%C", ch];
                                origIndices[digitCount++] = i;
                            }
                        }
                    }
                    textDigits = buf;
                }
                if (origIndices && digitCount >= digitToken.length) {
                    NSRange dFound = [textDigits rangeOfString:digitToken];
                    if (dFound.location != NSNotFound && NSMaxRange(dFound) <= digitCount) {
                        NSUInteger startIdx = origIndices[dFound.location];
                        NSUInteger endIdx = origIndices[NSMaxRange(dFound) - 1];
                        if (endIdx >= startIdx && endIdx < text.length) {
                            if (!attr) {
                                attr = [[NSMutableAttributedString alloc] initWithString:text
                                                                              attributes:@{
                                    NSForegroundColorAttributeName: baseColor,
                                    NSFontAttributeName: baseFont
                                }];
                                highlightBg = [[UIColor systemYellowColor] colorWithAlphaComponent:0.35];
                            }
                            [attr addAttribute:NSBackgroundColorAttributeName
                                         value:highlightBg
                                         range:NSMakeRange(startIdx, endIdx - startIdx + 1)];
                        }
                    }
                }
            }
        }
    }

    if (origIndices) {
        free(origIndices);
    }
    return attr;
}

+ (NSAttributedString *)highlightedString:(NSString *)text
                                    query:(NSString *)query
                                baseColor:(UIColor *)baseColor
                                 baseFont:(UIFont *)baseFont {
    NSArray<NSString *> *tokens = nil;
    NSArray<NSString *> *digitTokens = nil;
    if (query.length > 0) {
        [self cachedTokensForQuery:query outTokens:&tokens outDigitTokens:&digitTokens];
    }
    NSAttributedString *matched = [self highlightedStringIfMatched:text
                                                            tokens:tokens ?: @[]
                                                       digitTokens:digitTokens ?: @[]
                                                         baseColor:baseColor
                                                          baseFont:baseFont];
    if (matched) {
        return matched;
    }
    return [[NSAttributedString alloc] initWithString:text ?: @""
                                           attributes:@{
        NSForegroundColorAttributeName: baseColor,
        NSFontAttributeName: baseFont
    }];
}

- (void)configureWithRecord:(NXCallRecord *)record
                      query:(NSString *)query
               showSIMBadge:(BOOL)showSIMBadge {
    BOOL isMissed = (record.direction == NXCallDirectionMissed);
    UIColor *iconColor = isMissed ? [UIColor systemRedColor] : [UIColor secondaryLabelColor];
    UIColor *titleColor = isMissed ? [UIColor systemRedColor] : [UIColor labelColor];

    self.iconView.image = [NXCallResultCell cachedIconForDirection:record.direction isVideo:record.isVideo];
    self.iconView.tintColor = iconColor;

    NSArray<NSString *> *tokens = nil;
    NSArray<NSString *> *digitTokens = nil;
    if (query.length > 0) {
        [NXCallResultCell cachedTokensForQuery:query outTokens:&tokens outDigitTokens:&digitTokens];
    }

    NSString *displayTitle = (record.address.length > 0 && [record.displayName isEqualToString:record.address])
        ? [NXCallRecord formatPhoneNumber:record.address]
        : record.displayName;
    NSAttributedString *titleAttr = (tokens.count > 0)
        ? [NXCallResultCell highlightedStringIfMatched:displayTitle
                                                tokens:tokens
                                           digitTokens:digitTokens
                                             baseColor:titleColor
                                              baseFont:self.titleLabel.font]
        : nil;
    if (titleAttr) {
        self.titleLabel.attributedText = titleAttr;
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
    NSAttributedString *subAttr = (tokens.count > 0)
        ? [NXCallResultCell highlightedStringIfMatched:subText
                                                tokens:tokens
                                           digitTokens:digitTokens
                                             baseColor:[UIColor secondaryLabelColor]
                                              baseFont:self.subtitleLabel.font]
        : nil;
    if (subAttr) {
        self.subtitleLabel.attributedText = subAttr;
    } else {
        self.subtitleLabel.textColor = [UIColor secondaryLabelColor];
        self.subtitleLabel.text = subText;
    }

    self.dateLabel.text = [NXCallResultCell formatDisplayDate:record.date];

    NSString *dirLabel = (record.direction == NXCallDirectionMissed)
        ? NXLoc(@"未接来电", @"Missed call")
        : ((record.direction == NXCallDirectionOutgoing)
            ? NXLoc(@"呼出电话", @"Outgoing call")
            : NXLoc(@"呼入电话", @"Incoming call"));
    NSMutableArray<NSString *> *a11yParts = [NSMutableArray arrayWithCapacity:5];
    [a11yParts addObject:dirLabel];
    if (displayTitle.length > 0) [a11yParts addObject:displayTitle];
    if (showSIMBadge && record.simLabel.length > 0) [a11yParts addObject:record.simLabel];
    if (subText.length > 0) [a11yParts addObject:subText];
    if (self.dateLabel.text.length > 0) [a11yParts addObject:self.dateLabel.text];
    self.accessibilityLabel = [a11yParts componentsJoinedByString:@", "];
}

@end
