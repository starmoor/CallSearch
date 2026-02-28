#import "NXT9SearchEngine.h"
#import "NXCallCoreUtils.h"
#import "NXCallHistoryEngine.h"
#import "NXCallRecord.h"
#import <Contacts/Contacts.h>
#import <stdatomic.h>

@implementation NXT9Candidate
@end

@implementation NXT9SearchResult
@end

@interface NXT9CallStatEntry : NSObject
@property (nonatomic, assign) NSUInteger count;
@property (nonatomic, strong, nullable) NSDate *lastDate;
@property (nonatomic, copy, nullable) NSString *address;
@property (nonatomic, copy, nullable) NSString *location;
@end

@implementation NXT9CallStatEntry
@end

@interface NXT9SearchEngine () {
    dispatch_queue_t _t9Queue;
    NSArray<NXT9Candidate *> *_candidates;
    NSTimeInterval _lastBuildTimestamp;
    NSUInteger _lastBuiltCallCount;
    BOOL _isBuilding;
    NSString *_pendingQuery;
    void (^_pendingCompletion)(NSArray<NXT9SearchResult *> *results);
    atomic_uint_fast64_t _generation;
    atomic_uint_fast64_t _diagCandidateCount;
    atomic_bool _diagLoaded;
}
@end

@implementation NXT9SearchEngine

+ (instancetype)sharedEngine {
    static NXT9SearchEngine *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[NXT9SearchEngine alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _t9Queue = dispatch_queue_create("com.nx.callsearch.t9", DISPATCH_QUEUE_SERIAL);
        atomic_init(&_generation, 0);
        atomic_init(&_diagCandidateCount, 0);
        atomic_init(&_diagLoaded, false);
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(nx_handleCallHistoryChanged)
                                                     name:NXCallHistoryDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(nx_handleCallHistoryChanged)
                                                     name:CNContactStoreDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)nx_handleCallHistoryChanged {
    dispatch_async(_t9Queue, ^{
        self->_lastBuildTimestamp = 0;
        self->_lastBuiltCallCount = 0;
    });
}

#pragma mark - T9 Conversion Helpers

+ (NSDictionary<NSString *, NSString *> *)polyphonicSurnameMap {
    static NSDictionary<NSString *, NSString *> *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            @"曾": @"zeng", @"单": @"shan", @"解": @"xie", @"仇": @"qiu",
            @"区": @"ou", @"查": @"zha", @"重": @"chong", @"乐": @"yue",
            @"柏": @"bo", @"盖": @"ge", @"朴": @"piao", @"翟": @"zhai",
            @"缪": @"miao", @"冼": @"xian", @"祭": @"zhai", @"繁": @"po",
            @"秘": @"bi", @"折": @"she", @"尉": @"yu", @"覃": @"qin",
            @"种": @"chong", @"任": @"ren", @"华": @"hua", @"曲": @"qu"
        };
    });
    return map;
}

+ (unichar)t9DigitForCharacter:(unichar)ch {
    if (ch >= '0' && ch <= '9') {
        return ch;
    }
    if (ch >= 'A' && ch <= 'Z') {
        ch = (unichar)(ch - 'A' + 'a');
    }
    if (ch >= 'a' && ch <= 'c') return '2';
    if (ch >= 'd' && ch <= 'f') return '3';
    if (ch >= 'g' && ch <= 'i') return '4';
    if (ch >= 'j' && ch <= 'l') return '5';
    if (ch >= 'm' && ch <= 'o') return '6';
    if (ch >= 'p' && ch <= 's') return '7';
    if (ch >= 't' && ch <= 'v') return '8';
    if (ch >= 'w' && ch <= 'z') return '9';
    // Russian (Cyrillic) standard iOS dialpad layout:
    // 2: АБВГ  3: ДЕЁЖЗ  4: ИЙКЛ  5: МНОП  6: РСТУ  7: ФХЦЧ  8: ШЩЪЫ  9: ЬЭЮЯ
    if (ch >= 0x0410 && ch <= 0x042F) {
        ch = (unichar)(ch - 0x0410 + 0x0430);
    }
    if (ch == 0x0401 || ch == 0x0451) return '3'; // Ё/ё
    if (ch >= 0x0430 && ch <= 0x0433) return '2'; // а-г
    if (ch >= 0x0434 && ch <= 0x0437) return '3'; // д-з
    if (ch >= 0x0438 && ch <= 0x043B) return '4'; // и-л
    if (ch >= 0x043C && ch <= 0x043F) return '5'; // м-п
    if (ch >= 0x0440 && ch <= 0x0443) return '6'; // р-у
    if (ch >= 0x0444 && ch <= 0x0447) return '7'; // ф-ч
    if (ch >= 0x0448 && ch <= 0x044B) return '8'; // ш-ы
    if (ch >= 0x044C && ch <= 0x044F) return '9'; // ь-я
    return 0;
}

+ (void)extractT9ForName:(nullable NSString *)name
                initials:(NSString * _Nullable * _Nonnull)outInitials
                    full:(NSString * _Nullable * _Nonnull)outFull
                 offsets:(NSArray<NSNumber *> * _Nullable * _Nonnull)outOffsets {
    if (name.length == 0) {
        *outInitials = @"";
        *outFull = @"";
        *outOffsets = @[];
        return;
    }

    // Insert spaces at camelCase boundaries and map Cyrillic directly to T9 digits
    // before Latin transform (avoiding Cyrillic->Latin transliteration mismatch)
    NSMutableString *prepared = [NSMutableString stringWithCapacity:name.length * 2];
    unichar prev = 0;
    for (NSUInteger i = 0; i < name.length; i++) {
        unichar ch = [name characterAtIndex:i];
        BOOL isUpperASCII = (ch >= 'A' && ch <= 'Z');
        BOOL isLowerASCII = (prev >= 'a' && prev <= 'z');
        if (i > 0 && isUpperASCII && isLowerASCII) {
            [prepared appendString:@" "];
        }
        BOOL isCyrillic = ((ch >= 0x0410 && ch <= 0x044F) || ch == 0x0401 || ch == 0x0451);
        if (isCyrillic) {
            unichar cyrDigit = [self t9DigitForCharacter:ch];
            if (cyrDigit != 0) {
                [prepared appendFormat:@"%C", cyrDigit];
            }
        } else {
            [prepared appendFormat:@"%C", ch];
        }
        prev = ch;
    }

    CFMutableStringRef cfStr = (__bridge CFMutableStringRef)prepared;
    CFStringTransform(cfStr, NULL, kCFStringTransformToLatin, false);
    CFStringTransform(cfStr, NULL, kCFStringTransformStripCombiningMarks, false);

    NSString *lower = [prepared lowercaseString];
    NSMutableString *initials = [NSMutableString stringWithCapacity:16];
    NSMutableString *full = [NSMutableString stringWithCapacity:lower.length];
    NSMutableArray<NSNumber *> *offsets = [NSMutableArray arrayWithCapacity:16];

    BOOL inToken = NO;
    for (NSUInteger i = 0; i < lower.length; i++) {
        unichar ch = [lower characterAtIndex:i];
        unichar t9 = [self t9DigitForCharacter:ch];
        if (t9 != 0) {
            if (!inToken) {
                [offsets addObject:@(full.length)];
                [initials appendFormat:@"%C", t9];
                inToken = YES;
            }
            [full appendFormat:@"%C", t9];
        } else {
            inToken = NO;
        }
    }

    *outInitials = initials;
    *outFull = full;
    *outOffsets = offsets;
}

+ (NSRange)rangeInFormattedAddress:(NSString *)address
                 forNormalizedDigits:(NSString *)normalizedDigits
                         queryDigits:(NSString *)queryDigits {
    if (address.length == 0 || normalizedDigits.length == 0 || queryDigits.length == 0) {
        return NSMakeRange(NSNotFound, 0);
    }
    NSRange digitRange = [normalizedDigits rangeOfString:queryDigits];
    if (digitRange.location == NSNotFound) {
        return NSMakeRange(NSNotFound, 0);
    }

    NSUInteger targetStartDigit = digitRange.location;
    NSUInteger targetEndDigit = NSMaxRange(digitRange) - 1;
    NSUInteger charStart = NSNotFound;
    NSUInteger charEnd = NSNotFound;
    NSUInteger digitIndex = 0;

    for (NSUInteger i = 0; i < address.length; i++) {
        unichar ch = [address characterAtIndex:i];
        if (ch >= '0' && ch <= '9') {
            if (digitIndex == targetStartDigit) {
                charStart = i;
            }
            if (digitIndex == targetEndDigit) {
                charEnd = i;
                break;
            }
            digitIndex++;
        }
    }

    if (charStart != NSNotFound && charEnd != NSNotFound && charEnd >= charStart) {
        return NSMakeRange(charStart, charEnd - charStart + 1);
    }
    return NSMakeRange(NSNotFound, 0);
}

#pragma mark - Index Building

- (BOOL)needsRebuildLocked {
    if (!_candidates) {
        return YES;
    }
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - _lastBuildTimestamp > 60.0) {
        return YES;
    }
    if ([NXCallHistoryEngine sharedEngine].totalCount != _lastBuiltCallCount) {
        return YES;
    }
    return NO;
}

- (void)warmUpIfNeeded {
    dispatch_async(_t9Queue, ^{
        if ([self needsRebuildLocked] && !self->_isBuilding) {
            [self startRebuildLocked];
        }
    });
}

- (void)invalidateAndReload {
    dispatch_async(_t9Queue, ^{
        self->_lastBuildTimestamp = 0;
        if (!self->_isBuilding) {
            [self startRebuildLocked];
        }
    });
}

- (void)startRebuildLocked {
    _isBuilding = YES;
    [[NXCallHistoryEngine sharedEngine] fetchAllRecordsOnQueue:_t9Queue completion:^(NSArray<NXCallRecord *> *records) {
        NSArray<NXT9Candidate *> *built = [self buildCandidatesFromCallRecords:records];
        self->_candidates = built;
        self->_lastBuildTimestamp = [NSDate timeIntervalSinceReferenceDate];
        self->_lastBuiltCallCount = records.count;
        atomic_store_explicit(&self->_diagCandidateCount, (uint64_t)built.count, memory_order_relaxed);
        atomic_store_explicit(&self->_diagLoaded, true, memory_order_relaxed);
        self->_isBuilding = NO;
        NXCallLog(@"T9 index built: candidates=%lu fromRecords=%lu", (unsigned long)built.count, (unsigned long)records.count);

        NSString *pendingQ = self->_pendingQuery;
        void (^pendingBlock)(NSArray<NXT9SearchResult *> *) = self->_pendingCompletion;
        self->_pendingQuery = nil;
        self->_pendingCompletion = nil;

        if (pendingQ && pendingBlock) {
            uint64_t gen = atomic_load_explicit(&self->_generation, memory_order_relaxed);
            [self executeSearchLockedWithDigits:pendingQ generation:gen completion:pendingBlock];
        }
    }];
}

- (NSArray<NXT9Candidate *> *)buildCandidatesFromCallRecords:(NSArray<NXCallRecord *> *)records {
    // 1. Aggregate call stats keyed by strippedDigits
    NSMutableDictionary<NSString *, NXT9CallStatEntry *> *statsByKey = [NSMutableDictionary dictionary];
    for (NXCallRecord *rec in records) {
        if (rec.normalizedDigits.length == 0) {
            continue;
        }
        NSString *key = [NXCallRecord stripChinaPrefix:rec.normalizedDigits];
        if (key.length == 0) {
            key = rec.normalizedDigits;
        }
        NXT9CallStatEntry *entry = statsByKey[key];
        if (!entry) {
            entry = [[NXT9CallStatEntry alloc] init];
            entry.address = rec.address.length > 0 ? rec.address : rec.normalizedDigits;
            entry.location = rec.location;
            entry.lastDate = rec.date;
            statsByKey[key] = entry;
        }
        entry.count += 1;
        if (rec.date && (!entry.lastDate || [rec.date compare:entry.lastDate] == NSOrderedDescending)) {
            entry.lastDate = rec.date;
            if (rec.address.length > 0) {
                entry.address = rec.address;
            }
        }
        if (entry.location.length == 0 && rec.location.length > 0) {
            entry.location = rec.location;
        }
    }

    NSMutableArray<NXT9Candidate *> *candidates = [NSMutableArray array];
    NSMutableSet<NSString *> *coveredKeys = [NSMutableSet set];
    NSMutableSet<NSString *> *seenContactPairs = [NSMutableSet set];

    // 2. Enumerate Contacts
    if ([CNContactStore authorizationStatusForEntityType:CNEntityTypeContacts] == CNAuthorizationStatusAuthorized) {
        CNContactStore *store = [[CNContactStore alloc] init];
        NSArray<id<CNKeyDescriptor>> *keys = @[
            [CNContactFormatter descriptorForRequiredKeysForStyle:CNContactFormatterStyleFullName],
            CNContactIdentifierKey,
            CNContactGivenNameKey,
            CNContactFamilyNameKey,
            CNContactMiddleNameKey,
            CNContactNicknameKey,
            CNContactOrganizationNameKey,
            CNContactPhoneNumbersKey
        ];
        CNContactFetchRequest *request = [[CNContactFetchRequest alloc] initWithKeysToFetch:keys];
        NSError *error = nil;
        [store enumerateContactsWithFetchRequest:request error:&error usingBlock:^(CNContact * _Nonnull contact, BOOL * _Nonnull stop) {
            NSString *fullName = [CNContactFormatter stringFromContact:contact style:CNContactFormatterStyleFullName];
            if (fullName.length == 0) {
                fullName = contact.nickname.length > 0 ? contact.nickname : contact.organizationName;
            }
            if (fullName.length == 0) {
                return;
            }

            NSString *t9Init = nil;
            NSString *t9Full = nil;
            NSArray<NSNumber *> *offsets = nil;
            [NXT9SearchEngine extractT9ForName:fullName initials:&t9Init full:&t9Full offsets:&offsets];

            NSString *altInit = nil;
            NSString *altFull = nil;
            NSArray<NSNumber *> *altOffsets = nil;
            if (fullName.length > 0) {
                NSRange firstCharRange = [fullName rangeOfComposedCharacterSequenceAtIndex:0];
                NSString *firstChar = [fullName substringWithRange:firstCharRange];
                NSString *surnamePinyin = [NXT9SearchEngine polyphonicSurnameMap][firstChar];
                if (surnamePinyin.length > 0) {
                    NSString *rest = [fullName substringFromIndex:NSMaxRange(firstCharRange)];
                    NSString *altName = [NSString stringWithFormat:@"%@ %@", surnamePinyin, rest];
                    NSString *tmpInit = nil;
                    NSString *tmpFull = nil;
                    NSArray<NSNumber *> *tmpOffsets = nil;
                    [NXT9SearchEngine extractT9ForName:altName initials:&tmpInit full:&tmpFull offsets:&tmpOffsets];
                    if (![tmpFull isEqualToString:t9Full] || ![tmpInit isEqualToString:t9Init]) {
                        altInit = tmpInit;
                        altFull = tmpFull;
                        altOffsets = tmpOffsets;
                    }
                }
            }

            for (CNLabeledValue<CNPhoneNumber *> *labeled in contact.phoneNumbers) {
                NSString *rawAddr = labeled.value.stringValue;
                NSString *digits = [NXCallRecord normalizeDigits:rawAddr];
                if (digits.length == 0) {
                    continue;
                }
                NSString *stripped = [NXCallRecord stripChinaPrefix:digits];
                if (stripped.length == 0) {
                    stripped = digits;
                }

                NSString *pairKey = [NSString stringWithFormat:@"%@|%@", contact.identifier, stripped];
                if ([seenContactPairs containsObject:pairKey]) {
                    continue;
                }
                [seenContactPairs addObject:pairKey];
                [coveredKeys addObject:stripped];

                NXT9CallStatEntry *stat = statsByKey[stripped];

                NXT9Candidate *cand = [[NXT9Candidate alloc] init];
                cand.displayName = fullName;
                cand.address = rawAddr.length > 0 ? rawAddr : digits;
                cand.normalizedDigits = digits;
                cand.strippedDigits = stripped;
                cand.contactIdentifier = contact.identifier;
                cand.isContact = YES;
                cand.callCount = stat ? stat.count : 0;
                cand.lastCallDate = stat.lastDate;
                cand.t9Initials = t9Init ?: @"";
                cand.t9Full = t9Full ?: @"";
                cand.syllableOffsets = offsets ?: @[];
                cand.altT9Initials = altInit;
                cand.altT9Full = altFull;
                cand.altSyllableOffsets = altOffsets;

                NSMutableArray<NSString *> *subParts = [NSMutableArray array];
                NSString *labelStr = labeled.label.length > 0 ? [CNLabeledValue localizedStringForLabel:labeled.label] : nil;
                if (labelStr.length > 0) [subParts addObject:labelStr];
                if (stat.location.length > 0) [subParts addObject:stat.location];
                if (stat && stat.count > 0) [subParts addObject:[NSString stringWithFormat:NXLoc(@"通话%lu次", @"%lu calls"), (unsigned long)stat.count]];
                cand.subtitle = subParts.count > 0 ? [subParts componentsJoinedByString:@" · "] : (contact.organizationName.length > 0 ? contact.organizationName : nil);

                [candidates addObject:cand];
            }
        }];
    }

    // 3. Add unknown numbers from call history not covered by Contacts
    [statsByKey enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, NXT9CallStatEntry * _Nonnull stat, BOOL * _Nonnull stop) {
        if ([coveredKeys containsObject:key]) {
            return;
        }
        NSString *digits = [NXCallRecord normalizeDigits:stat.address];
        if (digits.length == 0) {
            return;
        }
        NXT9Candidate *cand = [[NXT9Candidate alloc] init];
        cand.displayName = stat.address ?: digits;
        cand.address = stat.address ?: digits;
        cand.normalizedDigits = digits;
        cand.strippedDigits = key;
        cand.isContact = NO;
        cand.callCount = stat.count;
        cand.lastCallDate = stat.lastDate;
        cand.t9Initials = @"";
        cand.t9Full = @"";
        cand.syllableOffsets = @[];

        NSMutableArray<NSString *> *subParts = [NSMutableArray array];
        if (stat.location.length > 0) [subParts addObject:stat.location];
        [subParts addObject:[NSString stringWithFormat:NXLoc(@"通话%lu次", @"%lu calls"), (unsigned long)stat.count]];
        cand.subtitle = [subParts componentsJoinedByString:@" · "];

        [candidates addObject:cand];
    }];

    return candidates;
}

#pragma mark - Search

+ (NSInteger)pinyinScoreForDigits:(NSString *)digits
                          initials:(nullable NSString *)initials
                              full:(nullable NSString *)full
                           offsets:(nullable NSArray<NSNumber *> *)offsets {
    if (initials.length == 0) return 0;
    if ([initials isEqualToString:digits]) {
        return 1200;
    }
    if ([initials hasPrefix:digits]) {
        return 1050;
    }
    if (full.length >= digits.length) {
        for (NSNumber *offsetNum in offsets) {
            NSUInteger off = offsetNum.unsignedIntegerValue;
            if (off + digits.length <= full.length) {
                NSRange r = [full rangeOfString:digits
                                        options:0
                                          range:NSMakeRange(off, full.length - off)];
                if (r.location == off) {
                    return (off == 0) ? 980 : 900;
                }
            }
        }
    }
    if (digits.length >= 2 && [initials containsString:digits]) {
        return 860;
    }
    return 0;
}

- (void)searchWithDigits:(nullable NSString *)rawInput
              completion:(void (^)(NSArray<NXT9SearchResult *> *results))completion {
    NSString *digits = [NXCallRecord normalizeDigits:rawInput];
    uint64_t gen = atomic_fetch_add_explicit(&_generation, 1, memory_order_relaxed) + 1;

    if (digits.length == 0) {
        dispatch_async(_t9Queue, ^{
            if (atomic_load_explicit(&self->_generation, memory_order_relaxed) == gen) {
                self->_pendingQuery = nil;
                self->_pendingCompletion = nil;
            }
        });
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (atomic_load_explicit(&self->_generation, memory_order_relaxed) == gen) {
                    completion(@[]);
                }
            });
        }
        return;
    }

    dispatch_async(_t9Queue, ^{
        if (atomic_load_explicit(&self->_generation, memory_order_relaxed) != gen) {
            return;
        }

        if (!self->_candidates) {
            self->_pendingQuery = digits;
            self->_pendingCompletion = [completion copy];
            if (!self->_isBuilding) {
                [self startRebuildLocked];
            }
            return;
        }

        if ([self needsRebuildLocked] && !self->_isBuilding) {
            [self startRebuildLocked];
        }

        [self executeSearchLockedWithDigits:digits generation:gen completion:completion];
    });
}

- (void)executeSearchLockedWithDigits:(NSString *)digits
                           generation:(uint64_t)gen
                           completion:(void (^)(NSArray<NXT9SearchResult *> *results))completion {
    NSArray<NXT9Candidate *> *candidates = _candidates;
    NSTimeInterval thirtyDaysAgo = [NSDate timeIntervalSinceReferenceDate] - (30.0 * 86400.0);
    NSMutableArray<NXT9SearchResult *> *matches = [NSMutableArray array];

    NSUInteger scanned = 0;
    for (NXT9Candidate *cand in candidates) {
        if ((++scanned & 0x3F) == 0 &&
            atomic_load_explicit(&_generation, memory_order_relaxed) != gen) {
            return;
        }

        NSInteger pinyinScore = [NXT9SearchEngine pinyinScoreForDigits:digits
                                                              initials:cand.t9Initials
                                                                  full:cand.t9Full
                                                               offsets:cand.syllableOffsets];
        if (cand.altT9Initials.length > 0) {
            NSInteger altScore = [NXT9SearchEngine pinyinScoreForDigits:digits
                                                               initials:cand.altT9Initials
                                                                   full:cand.altT9Full
                                                                offsets:cand.altSyllableOffsets];
            if (altScore > pinyinScore) {
                pinyinScore = altScore;
            }
        }

        NSInteger numberScore = 0;
        if ([cand.strippedDigits hasPrefix:digits] || [cand.normalizedDigits hasPrefix:digits]) {
            numberScore = 820;
        } else if ([cand.strippedDigits containsString:digits] || [cand.normalizedDigits containsString:digits]) {
            numberScore = 720;
        }

        NSInteger baseScore = MAX(pinyinScore, numberScore);
        if (baseScore == 0) {
            continue;
        }

        NSInteger totalScore = baseScore;
        if (cand.isContact) {
            totalScore += 30;
        }
        totalScore += (NSInteger)MIN(cand.callCount, 50);
        if (cand.lastCallDate && cand.lastCallDate.timeIntervalSinceReferenceDate >= thirtyDaysAgo) {
            totalScore += 25;
        }

        NXT9SearchResult *res = [[NXT9SearchResult alloc] init];
        res.candidate = cand;
        res.matchedByPinyin = (pinyinScore >= numberScore);
        res.score = totalScore;
        if (numberScore > 0) {
            res.matchedNumberRange = [NXT9SearchEngine rangeInFormattedAddress:cand.address
                                                           forNormalizedDigits:cand.normalizedDigits
                                                                   queryDigits:digits];
        } else {
            res.matchedNumberRange = NSMakeRange(NSNotFound, 0);
        }
        [matches addObject:res];
    }

    [matches sortUsingComparator:^NSComparisonResult(NXT9SearchResult *a, NXT9SearchResult *b) {
        if (a.score != b.score) {
            return a.score > b.score ? NSOrderedAscending : NSOrderedDescending;
        }
        NSDate *da = a.candidate.lastCallDate;
        NSDate *db = b.candidate.lastCallDate;
        if (da && db) {
            NSComparisonResult cmp = [db compare:da];
            if (cmp != NSOrderedSame) return cmp;
        } else if (da || db) {
            return da ? NSOrderedAscending : NSOrderedDescending;
        }
        return [a.candidate.displayName localizedCompare:b.candidate.displayName];
    }];

    if (matches.count > 30) {
        [matches removeObjectsInRange:NSMakeRange(30, matches.count - 30)];
    }

    NSArray<NXT9SearchResult *> *finalResults = [matches copy];
    if (completion) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (atomic_load_explicit(&self->_generation, memory_order_relaxed) == gen) {
                completion(finalResults);
            }
        });
    }
}

- (NSDictionary<NSString *, id> *)diagnosticSnapshot {
    return @{
        @"loaded": @(atomic_load_explicit(&_diagLoaded, memory_order_relaxed)),
        @"candidateCount": @((NSUInteger)atomic_load_explicit(&_diagCandidateCount, memory_order_relaxed)),
    };
}

@end
