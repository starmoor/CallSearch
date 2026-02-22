#import <UIKit/UIKit.h>

@class NXCallRecord;

NS_ASSUME_NONNULL_BEGIN

/// Safe KVC reader that swallows NSUndefinedKeyException.
FOUNDATION_EXPORT id _Nullable NXSafeKVC(id _Nullable obj, NSString *key);

/// Creates a compact native-style SIM short-label badge (e.g. "主" / "副").
FOUNDATION_EXPORT UILabel *NXMakeSIMBadgeLabel(void);

/// Checks whether a view is hosted inside an opaque UITableViewCell.
FOUNDATION_EXPORT BOOL NXIsInOpaqueTableCell(UIView *view);

/// Synchronizes preferredContentSize and enclosing UITableViewCell / tableHeaderView height.
FOUNDATION_EXPORT void NXSyncEnclosingTableHeight(UIViewController *vc, BOOL animated);

/// Presents a single-number delete confirmation or multi-number ActionSheet picker for a contact's records.
FOUNDATION_EXPORT void NXPresentDeleteAddressPicker(UIViewController *presenter,
                                                    NSArray<NXCallRecord *> *records,
                                                    UIView * _Nullable sourceView,
                                                    void (^ _Nullable onDeleted)(NSUInteger deletedCount));

NS_ASSUME_NONNULL_END
