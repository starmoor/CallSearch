#import <UIKit/UIKit.h>

@class NXCallRecord;

NS_ASSUME_NONNULL_BEGIN

/// Returns YES if the user's preferred language is Chinese (zh-*).
FOUNDATION_EXPORT BOOL NXIsChineseLocale(void);

/// Returns YES if the user's preferred language is Russian (ru-*).
FOUNDATION_EXPORT BOOL NXIsRussianLocale(void);

/// Lightweight zero-bundle bilingual localization helper (Chinese / English).
FOUNDATION_EXPORT NSString *NXLoc(NSString *zh, NSString *en);

/// Lightweight zero-bundle trilingual localization helper (Chinese / English / Russian).
FOUNDATION_EXPORT NSString *NXLoc3(NSString *zh, NSString *en, NSString *ru);

/// Localized placeholder title for calls without an address or contact name.
FOUNDATION_EXPORT NSString *NXUnknownNumberTitle(void);

/// Safe KVC reader that swallows NSUndefinedKeyException.
FOUNDATION_EXPORT id _Nullable NXSafeKVC(id _Nullable obj, NSString *key);

/// Fast relative call timestamp formatter using localtime_r (compact uses MM-dd / yy/MM/dd for inline cards).
FOUNDATION_EXPORT NSString *NXFormatRelativeCallDate(NSDate * _Nullable date, BOOL compact);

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
