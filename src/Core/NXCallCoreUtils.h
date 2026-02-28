#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

#define NX_HISTORY_CHANGED_DARWIN_NOTE "com.starmoor.callsearch.changed"

#ifdef __cplusplus
extern "C" {
#endif

/// Unified os_log helper (subsystem com.starmoor.callsearch).
void NXCallLog(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);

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

/// Masks middle digits of a phone number for privacy-preserving display/export (e.g. 138****5678).
FOUNDATION_EXPORT NSString *NXMaskPhoneNumber(NSString * _Nullable raw);

/// Posts the cross-process Darwin notification tagging the current PID so self-listeners ignore it.
FOUNDATION_EXPORT void NXPostCallHistoryDarwinChanged(void);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
