#import "NXCallCoreUtils.h"
#import <os/log.h>
#include <notify.h>
#include <time.h>
#include <unistd.h>

static os_log_t NXCallLogHandle(void) {
    static os_log_t sLog = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sLog = os_log_create("com.starmoor.callsearch", "CallSearch");
    });
    return sLog;
}

void NXCallLog(NSString *fmt, ...) {
    if (!fmt) return;
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    if (!msg) return;
    os_log(NXCallLogHandle(), "[CallSearch] %{public}@", msg);
}

BOOL NXIsChineseLocale(void) {
    static BOOL isZh = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *lang = [NSLocale preferredLanguages].firstObject.lowercaseString ?: @"";
        isZh = [lang hasPrefix:@"zh"];
    });
    return isZh;
}

BOOL NXIsRussianLocale(void) {
    static BOOL isRu = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *lang = [NSLocale preferredLanguages].firstObject.lowercaseString ?: @"";
        isRu = [lang hasPrefix:@"ru"];
    });
    return isRu;
}

NSString *NXLoc(NSString *zh, NSString *en) {
    return NXIsChineseLocale() ? zh : en;
}

NSString *NXLoc3(NSString *zh, NSString *en, NSString *ru) {
    if (NXIsChineseLocale()) return zh;
    if (NXIsRussianLocale()) return ru;
    return en;
}

NSString *NXUnknownNumberTitle(void) {
    return NXLoc(@"未知号码", @"Unknown");
}

id _Nullable NXSafeKVC(id _Nullable obj, NSString *key) {
    if (!obj || key.length == 0) return nil;
    @try {
        return [obj valueForKey:key];
    } @catch (__unused NSException *ex) {
        return nil;
    }
}

NSString *NXFormatRelativeCallDate(NSDate * _Nullable date, BOOL compact) {
    if (!date) {
        return compact ? NXLoc(@"未知时间", @"Unknown") : @"";
    }

    time_t targetTs = (time_t)floor(date.timeIntervalSince1970);
    time_t nowTs = time(NULL);
    struct tm targetTM;
    struct tm nowTM;
    if (localtime_r(&targetTs, &targetTM) == NULL || localtime_r(&nowTs, &nowTM) == NULL) {
        return @"";
    }

    if (targetTM.tm_year == nowTM.tm_year && targetTM.tm_yday == nowTM.tm_yday) {
        return [NSString stringWithFormat:NXLoc(@"今天 %02d:%02d", @"Today %02d:%02d"),
                targetTM.tm_hour, targetTM.tm_min];
    }

    struct tm yestTM = nowTM;
    yestTM.tm_mday -= 1;
    yestTM.tm_isdst = -1;
    if (mktime(&yestTM) != (time_t)-1 &&
        targetTM.tm_year == yestTM.tm_year && targetTM.tm_yday == yestTM.tm_yday) {
        return [NSString stringWithFormat:NXLoc(@"昨天 %02d:%02d", @"Yesterday %02d:%02d"),
                targetTM.tm_hour, targetTM.tm_min];
    }

    int mon = targetTM.tm_mon + 1;
    int day = targetTM.tm_mday;
    if (targetTM.tm_year == nowTM.tm_year) {
        return compact
            ? [NSString stringWithFormat:@"%02d-%02d %02d:%02d", mon, day, targetTM.tm_hour, targetTM.tm_min]
            : [NSString stringWithFormat:@"%02d/%02d %02d:%02d", mon, day, targetTM.tm_hour, targetTM.tm_min];
    }

    int fullYear = targetTM.tm_year + 1900;
    return compact
        ? [NSString stringWithFormat:@"%02d/%02d/%02d %02d:%02d", fullYear % 100, mon, day, targetTM.tm_hour, targetTM.tm_min]
        : [NSString stringWithFormat:@"%04d/%02d/%02d %02d:%02d", fullYear, mon, day, targetTM.tm_hour, targetTM.tm_min];
}

NSString *NXMaskPhoneNumber(NSString * _Nullable raw) {
    if (raw.length == 0) return @"";
    if ([raw containsString:@"@"]) {
        NSRange atRange = [raw rangeOfString:@"@"];
        if (atRange.location > 2) {
            return [NSString stringWithFormat:@"%@***%@",
                    [raw substringToIndex:2],
                    [raw substringFromIndex:atRange.location]];
        }
        return raw;
    }

    NSUInteger len = raw.length;
    NSUInteger digitCount = 0;
    for (NSUInteger i = 0; i < len; i++) {
        unichar ch = [raw characterAtIndex:i];
        if (ch >= '0' && ch <= '9') digitCount++;
    }
    if (digitCount < 7) {
        return raw;
    }

    NSUInteger keepPrefix = (digitCount >= 11) ? 3 : 2;
    NSUInteger keepSuffix = 4;
    NSMutableString *masked = [NSMutableString stringWithCapacity:len];
    NSUInteger seenDigits = 0;
    for (NSUInteger i = 0; i < len; i++) {
        unichar ch = [raw characterAtIndex:i];
        if (ch >= '0' && ch <= '9') {
            if (seenDigits >= keepPrefix && seenDigits < (digitCount - keepSuffix)) {
                [masked appendString:@"*"];
            } else {
                [masked appendFormat:@"%C", ch];
            }
            seenDigits++;
        } else {
            [masked appendFormat:@"%C", ch];
        }
    }
    return masked;
}

void NXPostCallHistoryDarwinChanged(void) {
    int tok = 0;
    if (notify_register_check(NX_HISTORY_CHANGED_DARWIN_NOTE, &tok) == NOTIFY_STATUS_OK) {
        notify_set_state(tok, (uint64_t)getpid());
        notify_cancel(tok);
    }
    notify_post(NX_HISTORY_CHANGED_DARWIN_NOTE);
}
