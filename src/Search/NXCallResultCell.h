#import <UIKit/UIKit.h>

@class NXCallRecord;

NS_ASSUME_NONNULL_BEGIN

@interface NXCallResultCell : UITableViewCell

@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *simBadgeLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *dateLabel;

+ (NSString *)formatDisplayDate:(nullable NSDate *)date;
+ (NSAttributedString *)highlightedString:(NSString *)text
                                    query:(NSString *)query
                                baseColor:(UIColor *)baseColor
                                 baseFont:(UIFont *)baseFont;

- (void)configureWithRecord:(NXCallRecord *)record
                      query:(NSString *)query
               showSIMBadge:(BOOL)showSIMBadge;

@end

NS_ASSUME_NONNULL_END
