#import "NXCallResultCell.h"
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

@end

