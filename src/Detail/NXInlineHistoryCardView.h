#import <UIKit/UIKit.h>
#import "NXCallRecord.h"

NS_ASSUME_NONNULL_BEGIN

@interface NXInlineHistoryCardView : UIView

@property (nonatomic, assign) BOOL embeddedInCardCell;
@property (nonatomic, copy, nullable) void (^onHeightChanged)(BOOL animated);
@property (nonatomic, copy, nullable) void (^onSelectRecord)(NXCallRecord *record, UIView *sourceView);
@property (nonatomic, copy, nullable) void (^onDeleteTapped)(UIView *sourceView);

- (void)showLoading;
- (void)updateWithRecords:(NSArray<NXCallRecord *> *)records stats:(nullable NXCallPeerStats *)stats;

@end

NS_ASSUME_NONNULL_END
