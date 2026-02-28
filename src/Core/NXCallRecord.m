#import "NXCallRecord.h"
#import "NXCallCoreUtils.h"
#import <dlfcn.h>
#import <time.h>

@interface NXCallRecord ()
@property (nonatomic, assign, readwrite) BOOL searchIndexBuilt;
@end

@implementation NXCallRecord

+ (NSString *)normalizeDigits:(nullable NSString *)raw {
    if (raw.length == 0) {
        return @"";
    }
    NSMutableString *digits = [NSMutableString stringWithCapacity:raw.length];
    NSUInteger len = raw.length;
    for (NSUInteger i = 0; i < len; i++) {
        unichar ch = [raw characterAtIndex:i];
        if (ch >= '0' && ch <= '9') {
            [digits appendFormat:@"%C", ch];
        }
    }
    return digits;
}

+ (NSString *)stripChinaPrefix:(NSString *)digits {
    if (digits.length > 11 && [digits hasPrefix:@"0086"]) {
        return [digits substringFromIndex:4];
    }
    if (digits.length == 13 && [digits hasPrefix:@"86"]) {
        return [digits substringFromIndex:2];
    }
    return digits;
}

+ (nullable NSString *)systemFormatPhoneNumber:(NSString *)cleaned {
    typedef CFTypeRef (*CFPhoneNumberCreateFn)(CFAllocatorRef, CFStringRef, CFStringRef);
    typedef CFStringRef (*CFPhoneNumberCreateStringFn)(CFAllocatorRef, CFTypeRef, CFOptionFlags);
    static CFPhoneNumberCreateFn createFn = NULL;
    static CFPhoneNumberCreateStringFn createStrFn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/CorePhoneNumbers.framework/CorePhoneNumbers", RTLD_LAZY);
        if (handle) {
            createFn = (CFPhoneNumberCreateFn)dlsym(handle, "CFPhoneNumberCreate");
            createStrFn = (CFPhoneNumberCreateStringFn)dlsym(handle, "CFPhoneNumberCreateString");
        }
    });
    if (!createFn || !createStrFn || cleaned.length == 0) return nil;
    CFTypeRef pn = createFn(kCFAllocatorDefault, (__bridge CFStringRef)cleaned, CFSTR("cn"));
    if (!pn) return nil;
    CFStringRef formatted = createStrFn(kCFAllocatorDefault, pn, 5);
    CFRelease(pn);
    if (!formatted) return nil;
    NSString *result = (__bridge_transfer NSString *)formatted;
    return result.length > 0 ? result : nil;
}

+ (NSString *)formatChinaLocalSubscriber:(NSString *)sub {
    if (sub.length == 8) {
        return [NSString stringWithFormat:@"%@ %@",
                [sub substringToIndex:4],
                [sub substringFromIndex:4]];
    }
    return sub;
}

+ (NSString *)formatPhoneNumber:(nullable NSString *)raw {
    if (raw.length == 0) return @"";

    static NSCache<NSString *, NSString *> *formatCache = nil;
    static dispatch_once_t cacheOnce;
    dispatch_once(&cacheOnce, ^{
        formatCache = [[NSCache alloc] init];
        formatCache.countLimit = 2048;
    });
    NSString *cached = [formatCache objectForKey:raw];
    if (cached) return cached;

    NSString *formatted = [self computeFormattedPhoneNumber:raw];
    if (formatted) {
        [formatCache setObject:formatted forKey:raw];
    }
    return formatted ?: @"";
}

+ (NSString *)computeFormattedPhoneNumber:(NSString *)raw {
    NSString *trimmed = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return @"";

    // Keep emails / alphanumeric identifiers untouched
    if ([trimmed containsString:@"@"]) return trimmed;
    NSCharacterSet *letters = [NSCharacterSet letterCharacterSet];
    if ([trimmed rangeOfCharacterFromSet:letters].location != NSNotFound) {
        return trimmed;
    }

    // Strip spaces, dashes, ASCII & fullwidth parentheses, middle dots
    NSMutableString *clean = [NSMutableString stringWithCapacity:trimmed.length];
    BOOL hasLeadingPlus = [trimmed hasPrefix:@"+"];
    if (hasLeadingPlus) {
        [clean appendString:@"+"];
    }
    for (NSUInteger i = 0; i < trimmed.length; i++) {
        unichar ch = [trimmed characterAtIndex:i];
        if (ch >= '0' && ch <= '9') {
            [clean appendFormat:@"%C", ch];
        } else if (ch == '*' || ch == '#') {
            return trimmed;
        }
    }

    if (clean.length <= (hasLeadingPlus ? 1 : 0)) {
        return trimmed;
    }

    // +86 ... (China international format)
    if ([clean hasPrefix:@"+86"] && clean.length > 3) {
        NSString *rest = [clean substringFromIndex:3];
        if (rest.length == 11 && [rest hasPrefix:@"1"]) {
            return [NSString stringWithFormat:@"+86 %@ %@ %@",
                    [rest substringWithRange:NSMakeRange(0, 3)],
                    [rest substringWithRange:NSMakeRange(3, 4)],
                    [rest substringWithRange:NSMakeRange(7, 4)]];
        }
        if (rest.length <= 6) {
            return [NSString stringWithFormat:@"+86 %@", rest];
        }
        if ([rest hasPrefix:@"0"] && rest.length >= 10 && rest.length <= 12) {
            NSString *areaPrefix2 = [rest substringToIndex:2];
            NSUInteger areaLen = ([areaPrefix2 isEqualToString:@"01"] || [areaPrefix2 isEqualToString:@"02"]) ? 3 : 4;
            if (rest.length > areaLen + 4) {
                NSString *area = [rest substringToIndex:areaLen];
                NSString *sub = [self formatChinaLocalSubscriber:[rest substringFromIndex:areaLen]];
                return [NSString stringWithFormat:@"+86 %@ %@", area, sub];
            }
        }
        if (rest.length >= 9 && rest.length <= 11 && ![rest hasPrefix:@"0"]) {
            if ([rest hasPrefix:@"10"] || [rest hasPrefix:@"2"]) {
                NSString *area = [rest substringToIndex:2];
                NSString *sub = [self formatChinaLocalSubscriber:[rest substringFromIndex:2]];
                return [NSString stringWithFormat:@"+86 %@ %@", area, sub];
            }
            if (![rest hasPrefix:@"1"]) {
                NSString *area = [rest substringToIndex:3];
                NSString *sub = [self formatChinaLocalSubscriber:[rest substringFromIndex:3]];
                return [NSString stringWithFormat:@"+86 %@ %@", area, sub];
            }
        }
        return [NSString stringWithFormat:@"+86 %@", rest];
    }

    // Other international numbers (+1, +852, +44, ...)
    if (hasLeadingPlus) {
        NSString *sys = [self systemFormatPhoneNumber:clean];
        return sys.length > 0 ? sys : trimmed;
    }

    // Domestic China numbers (no +)
    NSString *d = clean;
    if (d.length == 11 && [d hasPrefix:@"1"]) {
        return [NSString stringWithFormat:@"%@ %@ %@",
                [d substringWithRange:NSMakeRange(0, 3)],
                [d substringWithRange:NSMakeRange(3, 4)],
                [d substringWithRange:NSMakeRange(7, 4)]];
    }
    if (d.length == 10 && ([d hasPrefix:@"400"] || [d hasPrefix:@"800"])) {
        return [NSString stringWithFormat:@"%@ %@ %@",
                [d substringWithRange:NSMakeRange(0, 3)],
                [d substringWithRange:NSMakeRange(3, 3)],
                [d substringWithRange:NSMakeRange(6, 4)]];
    }
    if ([d hasPrefix:@"0"] && d.length >= 10 && d.length <= 12) {
        NSString *p2 = [d substringToIndex:2];
        NSUInteger areaLen = ([p2 isEqualToString:@"01"] || [p2 isEqualToString:@"02"]) ? 3 : 4;
        if (d.length > areaLen + 4) {
            NSString *area = [d substringToIndex:areaLen];
            NSString *sub = [self formatChinaLocalSubscriber:[d substringFromIndex:areaLen]];
            return [NSString stringWithFormat:@"%@ %@", area, sub];
        }
    }
    if (d.length <= 6) {
        return d;
    }
    NSString *sys = [self systemFormatPhoneNumber:d];
    return sys.length > 0 ? sys : trimmed;
}

+ (BOOL)isPureASCII:(NSString *)text {
    NSUInteger len = text.length;
    for (NSUInteger i = 0; i < len; i++) {
        if ([text characterAtIndex:i] > 0x7F) {
            return NO;
        }
    }
    return YES;
}

+ (void)computePinyinForString:(nullable NSString *)text
                          full:(NSString * _Nullable * _Nonnull)outFull
                      initials:(NSString * _Nullable * _Nonnull)outInitials {
    if (text.length == 0) {
        *outFull = @"";
        *outInitials = @"";
        return;
    }

    if ([self isPureASCII:text]) {
        NSString *lower = text.lowercaseString;
        *outFull = lower;
        *outInitials = lower;
        return;
    }

    static NSCache<NSString *, NSArray<NSString *> *> *pinyinCache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        pinyinCache = [[NSCache alloc] init];
        pinyinCache.countLimit = 4096;
    });

    NSArray<NSString *> *cached = [pinyinCache objectForKey:text];
    if (cached.count == 2) {
        *outFull = cached[0];
        *outInitials = cached[1];
        return;
    }

    NSMutableString *mutable = [text mutableCopy];
    CFMutableStringRef cfStr = (__bridge CFMutableStringRef)mutable;
    CFStringTransform(cfStr, NULL, kCFStringTransformToLatin, false);
    CFStringTransform(cfStr, NULL, kCFStringTransformStripCombiningMarks, false);

    NSString *lower = [mutable lowercaseString];
    NSArray<NSString *> *tokens = [lower componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableString *full = [NSMutableString stringWithCapacity:lower.length];
    NSMutableString *initials = [NSMutableString stringWithCapacity:tokens.count];

    for (NSString *token in tokens) {
        if (token.length == 0) {
            continue;
        }
        [full appendString:token];
        unichar first = [token characterAtIndex:0];
        if ((first >= 'a' && first <= 'z') || (first >= '0' && first <= '9')) {
            [initials appendFormat:@"%C", first];
        }
    }

    [pinyinCache setObject:@[full, initials] forKey:text];
    *outFull = full;
    *outInitials = initials;
}

+ (NSString *)fastDateSearchTextForDate:(NSDate *)date {
    time_t t = (time_t)[date timeIntervalSince1970];
    struct tm local;
    if (localtime_r(&t, &local) == NULL) {
        return @"";
    }
    int year = local.tm_year + 1900;
    int mon = local.tm_mon + 1;
    int day = local.tm_mday;
    char buf[64];
    int len = snprintf(buf, sizeof(buf), "%04d-%02d-%02d %04d/%02d/%02d %02d\xe6\x9c\x88%02d\xe6\x97\xa5",
                       year, mon, day, year, mon, day, mon, day);
    if (len <= 0) {
        return @"";
    }
    return [[NSString alloc] initWithBytes:buf length:(NSUInteger)len encoding:NSUTF8StringEncoding] ?: @"";
}

- (BOOL)isStandardVoiceService {
    if (self.isVideo) return NO;
    NSString *sp = self.serviceProvider;
    if (sp.length == 0) return YES;
    NSString *lower = sp.lowercaseString;
    return [lower isEqualToString:@"com.apple.telephony"] ||
           [lower isEqualToString:@"com.apple.mobilephone"];
}

- (NSString *)serviceDisplayName {
    NSString *sp = self.serviceProvider;
    if (sp.length == 0) {
        return self.isVideo ? NXLoc(@"视频", @"Video") : NXLoc(@"语音", @"Voice");
    }
    NSString *lower = sp.lowercaseString;
    if ([lower containsString:@"facetime"]) {
        return self.isVideo ? NXLoc(@"FaceTime 视频", @"FaceTime Video") : NXLoc(@"FaceTime 音频", @"FaceTime Audio");
    }
    if ([lower isEqualToString:@"com.apple.telephony"] || [lower isEqualToString:@"com.apple.mobilephone"]) {
        return NXLoc(@"语音", @"Voice");
    }
    if ([lower containsString:@"tencent.xin"]) {
        return NXLoc(@"微信", @"WeChat");
    }
    if ([lower containsString:@"whatsapp"]) {
        return @"WhatsApp";
    }
    if ([lower containsString:@"telegram"] || [lower containsString:@"ph.telegra"]) {
        return @"Telegram";
    }
    NSArray<NSString *> *parts = [sp componentsSeparatedByString:@"."];
    return parts.lastObject.length > 0 ? parts.lastObject : sp;
}

- (NSString *)directionDisplayName {
    switch (self.direction) {
        case NXCallDirectionOutgoing:
            return NXLoc(@"呼出", @"Outgoing");
        case NXCallDirectionMissed:
            return NXLoc(@"未接来电", @"Missed");
        case NXCallDirectionIncoming:
            return NXLoc(@"呼入", @"Incoming");
    }
}

- (NSString *)archiveUniqueKey {
    if (self.uniqueId.length > 0) {
        return self.uniqueId;
    }
    double zdate = self.date ? self.date.timeIntervalSinceReferenceDate : 0.0;
    return [NSString stringWithFormat:@"%.3f_%@_%ld", zdate, self.address ?: @"", (long)self.direction];
}

- (NSString *)formattedDuration {
    if (self.direction == NXCallDirectionMissed || self.duration <= 0) {
        return self.direction == NXCallDirectionMissed ? NXLoc(@"未接", @"Missed") : NXLoc(@"0秒", @"0s");
    }
    NSInteger totalSeconds = (NSInteger)llround(self.duration);
    if (totalSeconds <= 0) {
        totalSeconds = 1;
    }
    NSInteger hours = totalSeconds / 3600;
    NSInteger minutes = (totalSeconds % 3600) / 60;
    NSInteger seconds = totalSeconds % 60;
    if (hours > 0) {
        return [NSString stringWithFormat:NXLoc(@"%ld小时%ld分%ld秒", @"%ldh %ldm %lds"), (long)hours, (long)minutes, (long)seconds];
    }
    if (minutes > 0) {
        return [NSString stringWithFormat:NXLoc(@"%ld分%ld秒", @"%ldm %lds"), (long)minutes, (long)seconds];
    }
    return [NSString stringWithFormat:NXLoc(@"%ld秒", @"%lds"), (long)seconds];
}

+ (nullable NSURL *)dialURLForAddress:(nullable NSString *)address isVideo:(BOOL)isVideo {
    if (address.length == 0) return nil;
    if ([address containsString:@"@"]) {
        NSString *encoded = [address stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLHostAllowedCharacterSet]];
        NSString *scheme = isVideo ? @"facetime" : @"facetime-audio";
        return [NSURL URLWithString:[NSString stringWithFormat:@"%@://%@", scheme, encoded ?: address]];
    }
    NSMutableCharacterSet *allowed = [NSMutableCharacterSet decimalDigitCharacterSet];
    [allowed addCharactersInString:@"+*#,;"];
    NSMutableString *sanitized = [NSMutableString stringWithCapacity:address.length];
    for (NSUInteger i = 0; i < address.length; i++) {
        unichar ch = [address characterAtIndex:i];
        if ([allowed characterIsMember:ch]) {
            [sanitized appendFormat:@"%C", ch];
        }
    }
    if (sanitized.length == 0) return nil;
    return [NSURL URLWithString:[NSString stringWithFormat:@"tel://%@", sanitized]];
}

+ (nullable NSURL *)smsURLForAddress:(nullable NSString *)address {
    if (address.length == 0) return nil;
    NSString *encoded = [address stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]];
    return [NSURL URLWithString:[NSString stringWithFormat:@"sms:%@", encoded ?: address]];
}

- (void)ensureSearchIndex {
    if (!self.searchIndexBuilt) {
        [self buildSearchIndex];
    }
}

static BOOL NXOptionalStringsEqual(NSString * _Nullable a, NSString * _Nullable b) {
    if (a == b) return YES;
    if (!a || !b) return NO;
    return [a isEqualToString:b];
}

- (BOOL)copySearchIndexIfUnchangedFromRecord:(NXCallRecord *)other {
    if (!other || !other.searchIndexBuilt) return NO;
    if (!NXOptionalStringsEqual(self.displayName, other.displayName)) return NO;
    if (!NXOptionalStringsEqual(self.address, other.address)) return NO;
    if (!NXOptionalStringsEqual(self.nickname, other.nickname)) return NO;
    if (!NXOptionalStringsEqual(self.organization, other.organization)) return NO;
    if (!NXOptionalStringsEqual(self.location, other.location)) return NO;
    if (!NXOptionalStringsEqual(self.simLabel, other.simLabel)) return NO;
    if (!NXOptionalStringsEqual(self.simShortLabel, other.simShortLabel)) return NO;
    if (!NXOptionalStringsEqual(self.serviceProvider, other.serviceProvider)) return NO;
    if (self.isVideo != other.isVideo) return NO;
    if ((self.date == nil) != (other.date == nil)) return NO;
    if (self.date && fabs(self.date.timeIntervalSinceReferenceDate - other.date.timeIntervalSinceReferenceDate) > 0.5) {
        return NO;
    }

    self.searchableText = other.searchableText;
    self.pinyinFull = other.pinyinFull;
    self.pinyinInitials = other.pinyinInitials;
    self.dateSearchText = other.dateSearchText;
    self.searchIndexBuilt = YES;
    return YES;
}

- (void)buildSearchIndex {
    if (!self.normalizedDigits) {
        self.normalizedDigits = [NXCallRecord normalizeDigits:self.address];
    }
    if (self.displayName.length == 0) {
        self.displayName = self.address.length > 0 ? self.address : NXUnknownNumberTitle();
    }

    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:9];
    if (self.displayName.length > 0) [parts addObject:self.displayName.lowercaseString];
    if (self.address.length > 0) [parts addObject:self.address.lowercaseString];
    if (self.nickname.length > 0) [parts addObject:self.nickname.lowercaseString];
    if (self.organization.length > 0) [parts addObject:self.organization.lowercaseString];
    if (self.location.length > 0) [parts addObject:self.location.lowercaseString];
    if (self.simLabel.length > 0) [parts addObject:self.simLabel.lowercaseString];
    if (self.simShortLabel.length > 0) [parts addObject:self.simShortLabel.lowercaseString];
    NSString *svc = [self serviceDisplayName];
    if (svc.length > 0) [parts addObject:svc.lowercaseString];
    if (self.serviceProvider.length > 0) [parts addObject:self.serviceProvider.lowercaseString];

    self.searchableText = [parts componentsJoinedByString:@" "];

    // Build pinyin over name + nickname + organization + location + simLabel
    NSMutableArray<NSString *> *pinyinSources = [NSMutableArray arrayWithCapacity:5];
    if (self.displayName.length > 0) [pinyinSources addObject:self.displayName];
    if (self.nickname.length > 0) [pinyinSources addObject:self.nickname];
    if (self.organization.length > 0) [pinyinSources addObject:self.organization];
    if (self.location.length > 0) [pinyinSources addObject:self.location];
    if (self.simLabel.length > 0) [pinyinSources addObject:self.simLabel];

    if (pinyinSources.count > 0) {
        NSMutableArray<NSString *> *fullList = [NSMutableArray arrayWithCapacity:pinyinSources.count];
        NSMutableArray<NSString *> *initList = [NSMutableArray arrayWithCapacity:pinyinSources.count];
        for (NSString *src in pinyinSources) {
            NSString *f = nil;
            NSString *ini = nil;
            [NXCallRecord computePinyinForString:src full:&f initials:&ini];
            if (f.length > 0) [fullList addObject:f];
            if (ini.length > 0) [initList addObject:ini];
        }
        self.pinyinFull = [fullList componentsJoinedByString:@" "];
        self.pinyinInitials = [initList componentsJoinedByString:@" "];
    } else {
        self.pinyinFull = @"";
        self.pinyinInitials = @"";
    }

    if (self.date) {
        self.dateSearchText = [NXCallRecord fastDateSearchTextForDate:self.date];
    } else {
        self.dateSearchText = @"";
    }
    self.searchIndexBuilt = YES;
}

@end

@implementation NXCallPeerStats

- (NSString *)formattedTotalDuration {
    if (self.totalDuration <= 0) {
        return NXLoc(@"0秒", @"0s");
    }
    NSInteger totalSeconds = (NSInteger)llround(self.totalDuration);
    if (totalSeconds <= 0) {
        return NXLoc(@"0秒", @"0s");
    }
    if (totalSeconds < 60) {
        return [NSString stringWithFormat:NXLoc(@"%ld秒", @"%lds"), (long)totalSeconds];
    }
    if (totalSeconds < 3600) {
        NSInteger minutes = totalSeconds / 60;
        NSInteger seconds = totalSeconds % 60;
        if (seconds == 0) {
            return [NSString stringWithFormat:NXLoc(@"%ld分", @"%ldm"), (long)minutes];
        }
        return [NSString stringWithFormat:NXLoc(@"%ld分%ld秒", @"%ldm %lds"), (long)minutes, (long)seconds];
    }
    NSInteger hours = totalSeconds / 3600;
    NSInteger minutes = (totalSeconds % 3600) / 60;
    if (minutes == 0) {
        return [NSString stringWithFormat:NXLoc(@"%ld小时", @"%ldh"), (long)hours];
    }
    return [NSString stringWithFormat:NXLoc(@"%ld小时%ld分", @"%ldh %ldm"), (long)hours, (long)minutes];
}

@end
