#import "NXCallRecord.h"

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

+ (NSDateFormatter *)indexDateFormatter {
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
        formatter.dateFormat = @"yyyy-MM-dd yyyy/MM/dd MM月dd日";
    });
    return formatter;
}

- (NSString *)serviceDisplayName {
    NSString *sp = self.serviceProvider;
    if (sp.length == 0) {
        return self.isVideo ? @"视频" : @"语音";
    }
    NSString *lower = sp.lowercaseString;
    if ([lower containsString:@"facetime"]) {
        return self.isVideo ? @"FaceTime 视频" : @"FaceTime 音频";
    }
    if ([lower isEqualToString:@"com.apple.telephony"] || [lower isEqualToString:@"com.apple.mobilephone"]) {
        return @"语音";
    }
    if ([lower containsString:@"tencent.xin"]) {
        return @"微信";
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
            return @"呼出";
        case NXCallDirectionMissed:
            return @"未接来电";
        case NXCallDirectionIncoming:
            return @"呼入";
    }
}

- (NSString *)formattedDuration {
    if (self.direction == NXCallDirectionMissed || self.duration <= 0) {
        return self.direction == NXCallDirectionMissed ? @"未接" : @"0秒";
    }
    NSInteger totalSeconds = (NSInteger)llround(self.duration);
    if (totalSeconds <= 0) {
        totalSeconds = 1;
    }
    NSInteger hours = totalSeconds / 3600;
    NSInteger minutes = (totalSeconds % 3600) / 60;
    NSInteger seconds = totalSeconds % 60;
    if (hours > 0) {
        return [NSString stringWithFormat:@"%ld小时%ld分%ld秒", (long)hours, (long)minutes, (long)seconds];
    }
    if (minutes > 0) {
        return [NSString stringWithFormat:@"%ld分%ld秒", (long)minutes, (long)seconds];
    }
    return [NSString stringWithFormat:@"%ld秒", (long)seconds];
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

- (void)buildSearchIndex {
    if (!self.normalizedDigits) {
        self.normalizedDigits = [NXCallRecord normalizeDigits:self.address];
    }
    if (self.displayName.length == 0) {
        self.displayName = self.address.length > 0 ? self.address : @"未知号码";
    }

    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:7];
    if (self.displayName.length > 0) [parts addObject:self.displayName.lowercaseString];
    if (self.address.length > 0) [parts addObject:self.address.lowercaseString];
    if (self.nickname.length > 0) [parts addObject:self.nickname.lowercaseString];
    if (self.organization.length > 0) [parts addObject:self.organization.lowercaseString];
    if (self.location.length > 0) [parts addObject:self.location.lowercaseString];
    NSString *svc = [self serviceDisplayName];
    if (svc.length > 0) [parts addObject:svc.lowercaseString];
    if (self.serviceProvider.length > 0) [parts addObject:self.serviceProvider.lowercaseString];

    self.searchableText = [parts componentsJoinedByString:@" "];

    // Build pinyin over name + nickname + organization + location
    NSMutableArray<NSString *> *pinyinSources = [NSMutableArray arrayWithCapacity:4];
    if (self.displayName.length > 0) [pinyinSources addObject:self.displayName];
    if (self.nickname.length > 0) [pinyinSources addObject:self.nickname];
    if (self.organization.length > 0) [pinyinSources addObject:self.organization];
    if (self.location.length > 0) [pinyinSources addObject:self.location];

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
        @synchronized ([NXCallRecord class]) {
            self.dateSearchText = [[[NXCallRecord indexDateFormatter] stringFromDate:self.date] lowercaseString];
        }
    } else {
        self.dateSearchText = @"";
    }
}

@end

@implementation NXCallPeerStats

- (NSString *)formattedTotalDuration {
    if (self.totalDuration <= 0) {
        return @"0秒";
    }
    NSInteger totalSeconds = (NSInteger)llround(self.totalDuration);
    if (totalSeconds <= 0) {
        return @"0秒";
    }
    if (totalSeconds < 60) {
        return [NSString stringWithFormat:@"%ld秒", (long)totalSeconds];
    }
    if (totalSeconds < 3600) {
        NSInteger minutes = totalSeconds / 60;
        NSInteger seconds = totalSeconds % 60;
        if (seconds == 0) {
            return [NSString stringWithFormat:@"%ld分", (long)minutes];
        }
        return [NSString stringWithFormat:@"%ld分%ld秒", (long)minutes, (long)seconds];
    }
    NSInteger hours = totalSeconds / 3600;
    NSInteger minutes = (totalSeconds % 3600) / 60;
    if (minutes == 0) {
        return [NSString stringWithFormat:@"%ld小时", (long)hours];
    }
    return [NSString stringWithFormat:@"%ld小时%ld分", (long)hours, (long)minutes];
}

@end
