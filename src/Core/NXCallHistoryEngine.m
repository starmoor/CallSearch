#import "NXCallHistoryEngine_Private.h"
#import <Contacts/Contacts.h>
#import <dlfcn.h>
#import <notify.h>
#import <sys/stat.h>
#import <unistd.h>

NSString * const kNXCallHistoryDBPath = @"/private/var/mobile/Library/CallHistoryDB/CallHistory.storedata";
NSString * const kNXCallHistoryWALPath = @"/private/var/mobile/Library/CallHistoryDB/CallHistory.storedata-wal";
NSString * const kNXArchivePrimaryPath = @"/private/var/mobile/Library/CallHistoryDB/nx_call_archive.sqlite";

NSNotificationName const NXCallHistoryDidChangeNotification = @"NXCallHistoryDidChangeNotification";

@implementation NXSIMIdentity
@end

@implementation NXContactInfo
@end

@implementation NXCallHistoryEngine

+ (instancetype)sharedEngine {
    static NXCallHistoryEngine *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[NXCallHistoryEngine alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _engineQueue = dispatch_queue_create("com.nx.callsearch.engine", DISPATCH_QUEUE_SERIAL);
        _recordsLock = OS_UNFAIR_LOCK_INIT;
        _records = @[];
        _availableSIMs = @[];
        _activeSIMList = @[];
        _simIdentityMap = @{};
        _dataSourceDescription = NXLoc(@"未加载", @"Not loaded");
        _lastDBMtime = -1;
        _lastWALMtime = -1;
        _lastFallbackLoadTime = 0;
        _lastSIMLoadTime = 0;
        _deletedTombstones = [NSMutableDictionary dictionary];
        atomic_init(&_contactsDirty, false);
        atomic_init(&_searchGeneration, 0);
        _darwinNotifyToken = NOTIFY_TOKEN_INVALID;
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(nx_contactsDidChange)
                                                     name:CNContactStoreDidChangeNotification
                                                   object:nil];
        __weak typeof(self) weakSelf = self;
        notify_register_dispatch(NX_HISTORY_CHANGED_DARWIN_NOTE, &_darwinNotifyToken, _engineQueue, ^(int token) {
            uint64_t senderPid = 0;
            if (notify_get_state(token, &senderPid) == NOTIFY_STATUS_OK && senderPid == (uint64_t)getpid()) {
                return;
            }
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf->_lastDBMtime = -1;
            strongSelf->_lastWALMtime = -1;
            [strongSelf loadSynchronouslyIfNeededForce:YES];
            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:NXCallHistoryDidChangeNotification object:strongSelf];
            });
        });
    }
    return self;
}

- (void)dealloc {
    if (_darwinNotifyToken != NOTIFY_TOKEN_INVALID) {
        notify_cancel(_darwinNotifyToken);
        _darwinNotifyToken = NOTIFY_TOKEN_INVALID;
    }
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)nx_contactsDidChange {
    atomic_store_explicit(&_contactsDirty, true, memory_order_relaxed);
}

- (NSArray<NXCallRecord *> *)cachedRecords {
    os_unfair_lock_lock(&_recordsLock);
    NSArray<NXCallRecord *> *snapshot = _records;
    os_unfair_lock_unlock(&_recordsLock);
    return snapshot ?: @[];
}

- (void)setCachedRecordsSnapshot:(NSArray<NXCallRecord *> *)records {
    NSArray<NXCallRecord *> *immutable = [records copy] ?: @[];
    os_unfair_lock_lock(&_recordsLock);
    _records = immutable;
    os_unfair_lock_unlock(&_recordsLock);
}

#pragma mark - File Modification Helpers

+ (double)mtimeForPath:(NSString *)path {
    struct stat st;
    if (stat(path.fileSystemRepresentation, &st) == 0) {
        return (double)st.st_mtimespec.tv_sec + (double)st.st_mtimespec.tv_nsec / 1e9;
    }
    return -1;
}

#pragma mark - Contacts Index

- (void)loadContactsIfAuthorized {
    CNAuthorizationStatus status = [CNContactStore authorizationStatusForEntityType:CNEntityTypeContacts];
    if (status != CNAuthorizationStatusAuthorized) {
        return;
    }

    CNContactStore *store = [[CNContactStore alloc] init];
    NSArray<id<CNKeyDescriptor>> *keys = @[
        [CNContactFormatter descriptorForRequiredKeysForStyle:CNContactFormatterStyleFullName],
        CNContactIdentifierKey,
        CNContactGivenNameKey,
        CNContactFamilyNameKey,
        CNContactMiddleNameKey,
        CNContactNicknameKey,
        CNContactOrganizationNameKey,
        CNContactPhoneNumbersKey,
        CNContactEmailAddressesKey
    ];

    CNContactFetchRequest *request = [[CNContactFetchRequest alloc] initWithKeysToFetch:keys];
    NSMutableDictionary<NSString *, NXContactInfo *> *exactMap = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NXContactInfo *> *suffix11Map = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NXContactInfo *> *suffix8Map = [NSMutableDictionary dictionary];

    NSError *error = nil;
    [store enumerateContactsWithFetchRequest:request error:&error usingBlock:^(CNContact * _Nonnull contact, BOOL * _Nonnull stop) {
        NSString *fullName = [CNContactFormatter stringFromContact:contact style:CNContactFormatterStyleFullName];
        if (fullName.length == 0) {
            fullName = contact.nickname.length > 0 ? contact.nickname : contact.organizationName;
        }
        if (fullName.length == 0) {
            return;
        }

        NXContactInfo *info = [[NXContactInfo alloc] init];
        info.displayName = fullName;
        info.organization = contact.organizationName.length > 0 ? contact.organizationName : nil;
        info.nickname = contact.nickname.length > 0 ? contact.nickname : nil;
        info.identifier = contact.identifier;

        for (CNLabeledValue<CNPhoneNumber *> *labeled in contact.phoneNumbers) {
            NSString *digits = [NXCallRecord normalizeDigits:labeled.value.stringValue];
            if (digits.length == 0) {
                continue;
            }
            exactMap[digits] = info;
            NSString *stripped = [NXCallRecord stripChinaPrefix:digits];
            if (stripped.length > 0) {
                exactMap[stripped] = info;
            }
            if (stripped.length >= 11) {
                NSString *s11 = [stripped substringFromIndex:stripped.length - 11];
                if (!suffix11Map[s11]) {
                    suffix11Map[s11] = info;
                }
            }
            if (stripped.length >= 8) {
                NSString *s8 = [stripped substringFromIndex:stripped.length - 8];
                if (!suffix8Map[s8]) {
                    suffix8Map[s8] = info;
                }
            }
        }

        for (CNLabeledValue<NSString *> *emailVal in contact.emailAddresses) {
            NSString *email = emailVal.value.lowercaseString;
            if (email.length > 0) {
                exactMap[email] = info;
            }
        }
    }];

    if (!error) {
        _contactExactMap = exactMap;
        _contactSuffix11Map = suffix11Map;
        _contactSuffix8Map = suffix8Map;
        _contactsLoaded = YES;
    }
}

- (nullable NXContactInfo *)resolveContactForAddress:(nullable NSString *)address normalizedDigits:(NSString *)digits {
    if (_contactExactMap.count == 0) {
        return nil;
    }
    if (digits.length > 0) {
        NXContactInfo *info = _contactExactMap[digits];
        if (info) return info;

        NSString *stripped = [NXCallRecord stripChinaPrefix:digits];
        info = _contactExactMap[stripped];
        if (info) return info;

        if (stripped.length >= 11) {
            NSString *s11 = [stripped substringFromIndex:stripped.length - 11];
            info = _contactSuffix11Map[s11];
            if (info) return info;
        }
        if (stripped.length >= 8) {
            NSString *s8 = [stripped substringFromIndex:stripped.length - 8];
            info = _contactSuffix8Map[s8];
            if (info) return info;
        }
    }
    if (address.length > 0) {
        return _contactExactMap[address.lowercaseString];
    }
    return nil;
}

#pragma mark - Dual-SIM Resolution

+ (nullable NSString *)shortLabelFromFullLabel:(nullable NSString *)fullLabel {
    NSString *trimmed = [fullLabel stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return nil;
    NSRange firstRange = [trimmed rangeOfComposedCharacterSequenceAtIndex:0];
    return [trimmed substringWithRange:firstRange];
}

+ (nullable NSString *)normalizedUUIDString:(nullable id)raw {
    if (!raw) return nil;
    if ([raw isKindOfClass:[NSUUID class]]) {
        return [[(NSUUID *)raw UUIDString] uppercaseString];
    }
    if ([raw isKindOfClass:[NSString class]]) {
        NSString *s = [(NSString *)raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return s.length > 0 ? s.uppercaseString : nil;
    }
    if ([raw isKindOfClass:[NSData class]]) {
        NSData *d = (NSData *)raw;
        if (d.length == 16) {
            NSUUID *u = [[NSUUID alloc] initWithUUIDBytes:d.bytes];
            return u.UUIDString.uppercaseString;
        }
    }
    return nil;
}

+ (BOOL)isValidSIMUUID:(nullable NSString *)uuid {
    if (uuid.length == 0) return NO;
    return ![uuid isEqualToString:@"00000000-0000-0000-0000-000000000000"];
}

- (nullable NSString *)preferredSIMUUIDFromLocalUUID:(nullable NSString *)localUUID outgoingUUID:(nullable NSString *)outgoingUUID {
    NSString *local = [NXCallHistoryEngine isValidSIMUUID:localUUID] ? localUUID.uppercaseString : nil;
    NSString *outgoing = [NXCallHistoryEngine isValidSIMUUID:outgoingUUID] ? outgoingUUID.uppercaseString : nil;
    if (local && _simIdentityMap[local]) {
        return local;
    }
    if (outgoing && _simIdentityMap[outgoing]) {
        return outgoing;
    }
    return local ?: outgoing;
}

- (BOOL)loadSIMIdentities {
    _lastSIMLoadTime = [NSDate timeIntervalSinceReferenceDate];
    dlopen("/System/Library/PrivateFrameworks/TelephonyUtilities.framework/TelephonyUtilities", RTLD_LAZY);
    Class pmCls = NSClassFromString(@"TUCallProviderManager");
    if (!pmCls) {
        return NO;
    }

    NSMutableDictionary<NSString *, NXSIMIdentity *> *map = [NSMutableDictionary dictionary];
    NSMutableArray<NXSIMIdentity *> *activeList = [NSMutableArray array];

    @try {
        id pm = [[pmCls alloc] init];
        id provider = [NXCallHistoryEngine safeValueForObject:pm key:@"telephonyProvider"];
        NSArray *identities = [NXCallHistoryEngine safeValueForObject:provider key:@"prioritizedSenderIdentities"];
        if (![identities isKindOfClass:[NSArray class]] || identities.count == 0) {
            NSSet *set = [NXCallHistoryEngine safeValueForObject:provider key:@"senderIdentities"];
            if ([set isKindOfClass:[NSSet class]]) {
                identities = set.allObjects;
            }
        }
        if ([identities isKindOfClass:[NSArray class]]) {
            for (id ident in identities) {
                NSString *accountUUID = [NXCallHistoryEngine normalizedUUIDString:[NXCallHistoryEngine safeValueForObject:ident key:@"accountUUID"]];
                NSString *identUUID = [NXCallHistoryEngine normalizedUUIDString:[NXCallHistoryEngine safeValueForObject:ident key:@"UUID"]];
                NSString *primaryUUID = accountUUID ?: identUUID;
                if (![NXCallHistoryEngine isValidSIMUUID:primaryUUID]) continue;

                NSString *fullName = [NXCallHistoryEngine safeValueForObject:ident key:@"localizedName"];
                NSString *shortName = [NXCallHistoryEngine safeValueForObject:ident key:@"localizedShortName"];
                if (![fullName isKindOfClass:[NSString class]] || fullName.length == 0) {
                    fullName = [shortName isKindOfClass:[NSString class]] ? shortName : nil;
                }
                if (![shortName isKindOfClass:[NSString class]] || shortName.length == 0) {
                    shortName = [NXCallHistoryEngine shortLabelFromFullLabel:fullName];
                }
                if (fullName.length == 0 && shortName.length == 0) continue;

                id handleObj = [NXCallHistoryEngine safeValueForObject:ident key:@"handle"];
                NSString *phoneVal = [NXCallHistoryEngine safeValueForObject:handleObj key:@"value"];
                if (![phoneVal isKindOfClass:[NSString class]] || phoneVal.length == 0) {
                    phoneVal = nil;
                }

                NXSIMIdentity *sim = [[NXSIMIdentity alloc] init];
                sim.uuid = primaryUUID;
                sim.label = fullName ?: shortName;
                sim.shortLabel = shortName ?: fullName;
                sim.phoneNumber = phoneVal;
                sim.isActive = YES;

                [activeList addObject:sim];
                map[primaryUUID] = sim;
                if ([NXCallHistoryEngine isValidSIMUUID:identUUID] && !map[identUUID]) {
                    map[identUUID] = sim;
                }
            }
        }
    } @catch (__unused NSException *ex) {
    }

    BOOL changed = NO;
    if (_simIdentitiesLoaded) {
        if (activeList.count != _activeSIMList.count) {
            changed = YES;
        } else {
            for (NSUInteger i = 0; i < activeList.count; i++) {
                NXSIMIdentity *a = activeList[i];
                NXSIMIdentity *b = _activeSIMList[i];
                if (![a.uuid isEqualToString:b.uuid] ||
                    ![a.label isEqualToString:b.label] ||
                    ![a.shortLabel isEqualToString:b.shortLabel]) {
                    changed = YES;
                    break;
                }
            }
        }
    }

    _simIdentityMap = map;
    _activeSIMList = activeList;
    _simIdentitiesLoaded = YES;
    return changed;
}

- (void)applySIMInfoToRecord:(NXCallRecord *)rec {
    if (!rec || rec.simUUID.length == 0) return;
    NSString *key = rec.simUUID.uppercaseString;
    rec.simUUID = key;
    NXSIMIdentity *active = _simIdentityMap[key];
    if (active) {
        rec.simUUID = active.uuid;
        rec.simLabel = active.label;
        rec.simShortLabel = active.shortLabel;
        rec.simPhoneNumber = active.phoneNumber;
    } else if (rec.simLabel.length > 0 && rec.simShortLabel.length == 0) {
        rec.simShortLabel = [NXCallHistoryEngine shortLabelFromFullLabel:rec.simLabel];
    }
}

- (void)updateAvailableSIMsFromRecords:(NSArray<NXCallRecord *> *)records {
    NSMutableArray<NXSIMIdentity *> *all = [NSMutableArray array];
    NSMutableSet<NSString *> *seenUUIDs = [NSMutableSet set];

    for (NXSIMIdentity *sim in _activeSIMList) {
        if (sim.uuid.length > 0 && ![seenUUIDs containsObject:sim.uuid]) {
            [seenUUIDs addObject:sim.uuid];
            [all addObject:sim];
        }
    }

    // Collect historical (removed/inactive) SIMs that still have saved labels
    NSMutableSet<NSString *> *recordDistinctUUIDs = [NSMutableSet set];
    for (NXCallRecord *rec in records) {
        if (rec.simUUID.length == 0) continue;
        [recordDistinctUUIDs addObject:rec.simUUID];
        if (![seenUUIDs containsObject:rec.simUUID] && rec.simLabel.length > 0) {
            [seenUUIDs addObject:rec.simUUID];
            NXSIMIdentity *hist = [[NXSIMIdentity alloc] init];
            hist.uuid = rec.simUUID;
            hist.label = rec.simLabel;
            hist.shortLabel = rec.simShortLabel.length > 0
                ? rec.simShortLabel
                : ([NXCallHistoryEngine shortLabelFromFullLabel:rec.simLabel] ?: rec.simLabel);
            hist.isActive = NO;
            [all addObject:hist];
        }
    }

    self.availableSIMs = all;
    self.hasMultipleSIMs = (_activeSIMList.count >= 2 || all.count >= 2 || recordDistinctUUIDs.count >= 2);
}

#pragma mark - Deletion Tombstones & Index Reuse

- (void)recordDeletedTombstones:(NSSet<NSString *> *)keys {
    if (keys.count == 0) return;
    NSTimeInterval expiry = [NSDate timeIntervalSinceReferenceDate] + 30.0;
    NSNumber *expiryNum = @(expiry);
    for (NSString *key in keys) {
        if (key.length > 0) {
            _deletedTombstones[key] = expiryNum;
        }
    }
}

- (void)pruneExpiredTombstones {
    if (_deletedTombstones.count == 0) return;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    NSMutableArray<NSString *> *expired = nil;
    for (NSString *key in _deletedTombstones) {
        if (_deletedTombstones[key].doubleValue <= now) {
            if (!expired) expired = [NSMutableArray array];
            [expired addObject:key];
        }
    }
    if (expired.count > 0) {
        [_deletedTombstones removeObjectsForKeys:expired];
    }
}

- (nullable NSArray<NXCallRecord *> *)filterTombstonedRecords:(nullable NSArray<NXCallRecord *> *)records {
    [self pruneExpiredTombstones];
    if (_deletedTombstones.count == 0 || records.count == 0) {
        return records;
    }
    NSMutableArray<NXCallRecord *> *filtered = [NSMutableArray arrayWithCapacity:records.count];
    for (NXCallRecord *rec in records) {
        if ((rec.uniqueId.length > 0 && _deletedTombstones[rec.uniqueId] != nil) ||
            _deletedTombstones[[rec archiveUniqueKey]] != nil) {
            continue;
        }
        [filtered addObject:rec];
    }
    return filtered;
}

- (void)preserveSearchIndexesFrom:(NSArray<NXCallRecord *> *)oldRecords into:(NSArray<NXCallRecord *> *)newRecords {
    if (oldRecords.count == 0 || newRecords.count == 0) return;
    NSMutableDictionary<NSString *, NXCallRecord *> *oldMap = [NSMutableDictionary dictionaryWithCapacity:oldRecords.count];
    for (NXCallRecord *rec in oldRecords) {
        oldMap[[rec archiveUniqueKey]] = rec;
    }
    for (NXCallRecord *rec in newRecords) {
        NXCallRecord *old = oldMap[[rec archiveUniqueKey]];
        if (old) {
            [rec copySearchIndexIfUnchangedFromRecord:old];
        }
    }
}

#pragma mark - Public Reload & Search

- (void)reloadIfNeededWithCompletion:(nullable void (^)(NSUInteger, NSString * _Nullable))completion {
    [self reloadInternalForce:NO completion:completion];
}

- (void)forceReloadWithCompletion:(nullable void (^)(NSUInteger, NSString * _Nullable))completion {
    [self reloadInternalForce:YES completion:completion];
}

- (void)reloadInternalForce:(BOOL)force completion:(nullable void (^)(NSUInteger, NSString * _Nullable))completion {
    dispatch_async(_engineQueue, ^{
        [self loadSynchronouslyIfNeededForce:force];
        NSUInteger count = self->_records.count;
        NSString *err = self->_lastErrorMessage;
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(count, err);
            });
        }
    });
}

- (void)scheduleSearchIndexWarmUpForRecords:(NSArray<NXCallRecord *> *)records startIndex:(NSUInteger)startIndex {
    if (startIndex >= records.count) return;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        dispatch_async(strongSelf->_engineQueue, ^{
            if (strongSelf->_records != records) return;
            NSUInteger endIndex = MIN(startIndex + 256, records.count);
            for (NSUInteger i = startIndex; i < endIndex; i++) {
                [records[i] ensureSearchIndex];
            }
            if (endIndex < records.count) {
                [strongSelf scheduleSearchIndexWarmUpForRecords:records startIndex:endIndex];
            }
        });
    });
}

- (void)loadSynchronouslyIfNeededForce:(BOOL)force {
    double dbMtime = [NXCallHistoryEngine mtimeForPath:kNXCallHistoryDBPath];
    double walMtime = [NXCallHistoryEngine mtimeForPath:kNXCallHistoryWALPath];
    BOOL statUnavailable = (dbMtime < 0 && walMtime < 0);
    NSTimeInterval nowTs = [NSDate timeIntervalSinceReferenceDate];
    BOOL contactsDirty = atomic_exchange_explicit(&_contactsDirty, false, memory_order_relaxed);
    BOOL simChanged = NO;
    if (!_simIdentitiesLoaded || force || (nowTs - _lastSIMLoadTime) >= 60.0) {
        simChanged = [self loadSIMIdentities];
    }

    if (!force && !contactsDirty && !simChanged && _records.count > 0) {
        BOOL cacheValid = statUnavailable
            ? (_lastFallbackLoadTime > 0 && (nowTs - _lastFallbackLoadTime) < 10.0)
            : (dbMtime == _lastDBMtime && walMtime == _lastWALMtime);
        if (cacheValid) {
            return;
        }
    }

    NSArray<NXCallRecord *> *previousRecords = _records;
    self.isLoading = YES;
    if (!_contactsLoaded || contactsDirty || force) {
        [self loadContactsIfAuthorized];
    }

    NSString *sqliteErr = nil;
    NSString *chErr = nil;
    NSString *sourceDesc = @"CallHistoryDB";
    NSArray<NXCallRecord *> *systemRecords = nil;
    BOOL archiveOverride = ([NSProcessInfo processInfo].environment[@"NX_CALLSEARCH_ARCHIVE_PATH"].length > 0);
    if (!archiveOverride) {
        systemRecords = [self loadFromSQLiteWithError:&sqliteErr];
        if (systemRecords.count == 0) {
            NSArray<NXCallRecord *> *fallback = [self loadFromCHManagerWithError:&chErr];
            if (fallback.count > 0) {
                systemRecords = fallback;
                sourceDesc = @"CHManager";
            }
        }
    }

    systemRecords = [self filterTombstonedRecords:systemRecords];
    self.systemCount = systemRecords.count;
    NSArray<NXCallRecord *> *archived = [self syncAndLoadArchiveWithSystemRecords:systemRecords];

    if (archived != nil && (archived.count > 0 || systemRecords != nil)) {
        if (!contactsDirty && !simChanged && !force) {
            [self preserveSearchIndexesFrom:previousRecords into:archived];
        }
        [self setCachedRecordsSnapshot:archived];
        _lastDBMtime = dbMtime;
        _lastWALMtime = walMtime;
        _lastFallbackLoadTime = statUnavailable ? nowTs : 0;
        self.archiveEnabled = YES;
        self.totalCount = archived.count;
        self.dataSourceDescription = NXLoc(@"永久归档", @"Archive");
        self.lastErrorMessage = nil;
        [self updateAvailableSIMsFromRecords:_records];
        self.isLoading = NO;
        [self scheduleSearchIndexWarmUpForRecords:_records startIndex:0];
        NXCallLog(@"history loaded (archive): total=%lu system=%lu sims=%lu", (unsigned long)self.totalCount, (unsigned long)self.systemCount, (unsigned long)self.availableSIMs.count);
        return;
    }

    self.archiveEnabled = NO;
    if (systemRecords.count > 0) {
        if (!contactsDirty && !simChanged && !force) {
            [self preserveSearchIndexesFrom:previousRecords into:systemRecords];
        }
        [self setCachedRecordsSnapshot:systemRecords];
        _lastDBMtime = dbMtime;
        _lastWALMtime = walMtime;
        _lastFallbackLoadTime = statUnavailable ? nowTs : 0;
        self.totalCount = systemRecords.count;
        self.dataSourceDescription = sourceDesc;
        self.lastErrorMessage = nil;
    } else if (systemRecords != nil) {
        [self setCachedRecordsSnapshot:@[]];
        _lastDBMtime = dbMtime;
        _lastWALMtime = walMtime;
        _lastFallbackLoadTime = statUnavailable ? nowTs : 0;
        self.totalCount = 0;
        self.dataSourceDescription = sourceDesc;
        self.lastErrorMessage = nil;
    } else {
        self.lastErrorMessage = sqliteErr ?: chErr;
    }
    [self updateAvailableSIMsFromRecords:_records];
    self.isLoading = NO;
    [self scheduleSearchIndexWarmUpForRecords:_records startIndex:0];
    NXCallLog(@"history loaded (%@): total=%lu system=%lu sims=%lu err=%@", self.dataSourceDescription, (unsigned long)self.totalCount, (unsigned long)self.systemCount, (unsigned long)self.availableSIMs.count, self.lastErrorMessage ?: @"none");
}

+ (BOOL)record:(NXCallRecord *)rec matchesScope:(NXCallSearchScope)scope {
    switch (scope) {
        case NXCallSearchScopeAll:
            return YES;
        case NXCallSearchScopeMissed:
            return rec.direction == NXCallDirectionMissed;
        case NXCallSearchScopeOutgoing:
            return rec.direction == NXCallDirectionOutgoing;
        case NXCallSearchScopeIncoming:
            return rec.direction == NXCallDirectionIncoming;
    }
}

+ (BOOL)record:(NXCallRecord *)rec matchesTokens:(NSArray<NSString *> *)tokens digitTokens:(NSArray<NSString *> *)digitTokens {
    [rec ensureSearchIndex];
    for (NSUInteger i = 0; i < tokens.count; i++) {
        NSString *token = tokens[i];
        NSString *digits = digitTokens[i];
        BOOL matched = NO;

        if ([rec.searchableText containsString:token] ||
            [rec.pinyinFull containsString:token] ||
            [rec.pinyinInitials containsString:token] ||
            [rec.dateSearchText containsString:token]) {
            matched = YES;
        } else if (digits.length > 0 && rec.normalizedDigits.length > 0) {
            if ([rec.normalizedDigits containsString:digits]) {
                matched = YES;
            } else {
                NSString *strippedToken = [NXCallRecord stripChinaPrefix:digits];
                if (strippedToken.length > 0 && [rec.normalizedDigits containsString:strippedToken]) {
                    matched = YES;
                }
            }
        }

        if (!matched) {
            return NO;
        }
    }
    return YES;
}

- (void)searchWithQuery:(nullable NSString *)query
                  scope:(NXCallSearchScope)scope
             completion:(void (^)(NSArray<NXCallRecord *> *results, NSUInteger totalCount, NSString *statusText))completion {
    [self searchWithQuery:query scope:scope startDate:nil endDate:nil simUUID:nil completion:completion];
}

- (void)searchWithQuery:(nullable NSString *)query
                  scope:(NXCallSearchScope)scope
              startDate:(nullable NSDate *)startDate
                endDate:(nullable NSDate *)endDate
             completion:(void (^)(NSArray<NXCallRecord *> *results, NSUInteger totalCount, NSString *statusText))completion {
    [self searchWithQuery:query scope:scope startDate:startDate endDate:endDate simUUID:nil completion:completion];
}

- (void)searchWithQuery:(nullable NSString *)query
                  scope:(NXCallSearchScope)scope
              startDate:(nullable NSDate *)startDate
                endDate:(nullable NSDate *)endDate
                simUUID:(nullable NSString *)simUUID
             completion:(void (^)(NSArray<NXCallRecord *> *results, NSUInteger totalCount, NSString *statusText))completion {
    uint64_t gen = atomic_fetch_add_explicit(&_searchGeneration, 1, memory_order_relaxed) + 1;
    NSString *trimmed = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    NSString *targetSIM = simUUID.length > 0 ? simUUID.uppercaseString : nil;
    BOOL hasStart = (startDate != nil);
    BOOL hasEnd = (endDate != nil);
    NSTimeInterval startTs = hasStart ? startDate.timeIntervalSince1970 : 0;
    NSTimeInterval endTs = hasEnd ? endDate.timeIntervalSince1970 : 0;

    dispatch_async(_engineQueue, ^{
        if (atomic_load_explicit(&self->_searchGeneration, memory_order_relaxed) != gen) {
            return;
        }

        [self loadSynchronouslyIfNeededForce:NO];

        if (atomic_load_explicit(&self->_searchGeneration, memory_order_relaxed) != gen) {
            return;
        }

        NSArray<NXCallRecord *> *allRecords = self->_records;
        NSUInteger total = allRecords.count;
        NSMutableArray<NXCallRecord *> *matched = [NSMutableArray array];

        if (trimmed.length == 0) {
            if (scope == NXCallSearchScopeAll && !hasStart && !hasEnd && !targetSIM) {
                [matched addObjectsFromArray:allRecords];
            } else {
                for (NXCallRecord *rec in allRecords) {
                    if (![NXCallHistoryEngine record:rec matchesScope:scope]) continue;
                    if (targetSIM && ![rec.simUUID isEqualToString:targetSIM]) continue;
                    if (hasStart && (!rec.date || rec.date.timeIntervalSince1970 < startTs)) continue;
                    if (hasEnd && (!rec.date || rec.date.timeIntervalSince1970 >= endTs)) continue;
                    [matched addObject:rec];
                }
            }
        } else {
            NSArray<NSString *> *rawTokens = [trimmed.lowercaseString componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSMutableArray<NSString *> *tokens = [NSMutableArray arrayWithCapacity:rawTokens.count];
            NSMutableArray<NSString *> *digitTokens = [NSMutableArray arrayWithCapacity:rawTokens.count];
            for (NSString *t in rawTokens) {
                if (t.length > 0) {
                    [tokens addObject:t];
                    [digitTokens addObject:[NXCallRecord normalizeDigits:t]];
                }
            }

            NSUInteger scanned = 0;
            for (NXCallRecord *rec in allRecords) {
                if ((++scanned & 0x3F) == 0 &&
                    atomic_load_explicit(&self->_searchGeneration, memory_order_relaxed) != gen) {
                    return;
                }
                if (![NXCallHistoryEngine record:rec matchesScope:scope]) {
                    continue;
                }
                if (targetSIM && ![rec.simUUID isEqualToString:targetSIM]) {
                    continue;
                }
                if (hasStart && (!rec.date || rec.date.timeIntervalSince1970 < startTs)) {
                    continue;
                }
                if (hasEnd && (!rec.date || rec.date.timeIntervalSince1970 >= endTs)) {
                    continue;
                }
                if ([NXCallHistoryEngine record:rec matchesTokens:tokens digitTokens:digitTokens]) {
                    [matched addObject:rec];
                }
            }
        }

        NSString *statusText = nil;
        if (self.lastErrorMessage.length > 0 && total == 0) {
            statusText = [NSString stringWithFormat:NXLoc(@"读取失败: %@", @"Load failed: %@"), self.lastErrorMessage];
        } else if (self.archiveEnabled && total > self.systemCount) {
            statusText = [NSString stringWithFormat:NXLoc(@"找到 %lu 条结果 · 共 %lu 条（永久归档，系统 %lu 条）", @"%lu matched · %lu total (Archive, %lu system)"),
                          (unsigned long)matched.count,
                          (unsigned long)total,
                          (unsigned long)self.systemCount];
        } else if (self.archiveEnabled) {
            statusText = [NSString stringWithFormat:NXLoc(@"找到 %lu 条结果 · 共 %lu 条（永久归档）", @"%lu matched · %lu total (Archive)"),
                          (unsigned long)matched.count,
                          (unsigned long)total];
        } else {
            statusText = [NSString stringWithFormat:NXLoc(@"找到 %lu 条结果 · 共 %lu 条（%@）", @"%lu matched · %lu total (%@)"),
                          (unsigned long)matched.count,
                          (unsigned long)total,
                          self.dataSourceDescription];
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            if (atomic_load_explicit(&self->_searchGeneration, memory_order_relaxed) == gen) {
                completion(matched, total, statusText);
            }
        });
    });
}

+ (BOOL)record:(NXCallRecord *)rec
    matchesSeed:(NXCallRecord *)seedRecord
      seedDigitsKey:(nullable NSString *)seedDigitsKey
     seedLowerAddress:(nullable NSString *)seedLowerAddress {
    if (seedRecord.contactIdentifier.length > 0) {
        return rec.contactIdentifier.length > 0 && [rec.contactIdentifier isEqualToString:seedRecord.contactIdentifier];
    }
    if (seedDigitsKey.length > 0) {
        if (rec.normalizedDigits.length == 0) {
            return NO;
        }
        NSString *recKey = [NXCallRecord stripChinaPrefix:rec.normalizedDigits];
        if (recKey.length == 0) {
            recKey = rec.normalizedDigits;
        }
        return [recKey isEqualToString:seedDigitsKey];
    }
    if (seedLowerAddress.length > 0) {
        return rec.address.length > 0 && [rec.address.lowercaseString isEqualToString:seedLowerAddress];
    }
    if (seedRecord.uniqueId.length > 0 && rec.uniqueId.length > 0) {
        return [rec.uniqueId isEqualToString:seedRecord.uniqueId];
    }
    return rec == seedRecord;
}

- (void)fetchHistoryForRecord:(NXCallRecord *)seedRecord
                        scope:(NXCallSearchScope)scope
                   completion:(void (^)(NSArray<NXCallRecord *> *records, NXCallPeerStats *stats))completion {
    dispatch_async(_engineQueue, ^{
        [self loadSynchronouslyIfNeededForce:NO];

        NSString *seedDigitsKey = nil;
        if (seedRecord.contactIdentifier.length == 0 && seedRecord.normalizedDigits.length > 0) {
            seedDigitsKey = [NXCallRecord stripChinaPrefix:seedRecord.normalizedDigits];
            if (seedDigitsKey.length == 0) {
                seedDigitsKey = seedRecord.normalizedDigits;
            }
        }
        NSString *seedLowerAddress = nil;
        if (seedRecord.contactIdentifier.length == 0 && seedDigitsKey.length == 0 && seedRecord.address.length > 0) {
            seedLowerAddress = seedRecord.address.lowercaseString;
        }

        NXCallPeerStats *stats = [[NXCallPeerStats alloc] init];
        NSMutableArray<NXCallRecord *> *filtered = [NSMutableArray array];

        for (NXCallRecord *rec in self->_records) {
            if (![NXCallHistoryEngine record:rec
                                  matchesSeed:seedRecord
                                seedDigitsKey:seedDigitsKey
                             seedLowerAddress:seedLowerAddress]) {
                continue;
            }

            stats.totalCount += 1;
            switch (rec.direction) {
                case NXCallDirectionIncoming:
                    stats.incomingCount += 1;
                    break;
                case NXCallDirectionOutgoing:
                    stats.outgoingCount += 1;
                    break;
                case NXCallDirectionMissed:
                    stats.missedCount += 1;
                    break;
            }
            if (rec.duration > 0) {
                stats.totalDuration += rec.duration;
            }
            if (rec.date) {
                if (!stats.firstCallDate || [rec.date compare:stats.firstCallDate] == NSOrderedAscending) {
                    stats.firstCallDate = rec.date;
                }
                if (!stats.lastCallDate || [rec.date compare:stats.lastCallDate] == NSOrderedDescending) {
                    stats.lastCallDate = rec.date;
                }
            }

            if ([NXCallHistoryEngine record:rec matchesScope:scope]) {
                [filtered addObject:rec];
            }
        }

        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(filtered, stats);
            });
        }
    });
}

- (void)fetchAllRecordsWithCompletion:(void (^)(NSArray<NXCallRecord *> *records))completion {
    [self fetchAllRecordsOnQueue:dispatch_get_main_queue() completion:completion];
}

- (void)fetchAllRecordsOnQueue:(nullable dispatch_queue_t)queue completion:(void (^)(NSArray<NXCallRecord *> *records))completion {
    dispatch_queue_t callbackQueue = queue ?: dispatch_get_main_queue();
    dispatch_async(_engineQueue, ^{
        [self loadSynchronouslyIfNeededForce:NO];
        NSArray<NXCallRecord *> *snapshot = [self->_records copy] ?: @[];
        if (completion) {
            dispatch_async(callbackQueue, ^{
                completion(snapshot);
            });
        }
    });
}

@end
