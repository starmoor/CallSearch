#import "NXCallHistoryEngine.h"
#import <Contacts/Contacts.h>
#import <sqlite3.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <sys/stat.h>
#import <stdatomic.h>

static NSString * const kCallHistoryDBPath = @"/private/var/mobile/Library/CallHistoryDB/CallHistory.storedata";
static NSString * const kCallHistoryWALPath = @"/private/var/mobile/Library/CallHistoryDB/CallHistory.storedata-wal";
static NSString * const kArchivePrimaryPath = @"/private/var/mobile/Library/CallHistoryDB/nx_call_archive.sqlite";

NSNotificationName const NXCallHistoryDidChangeNotification = @"NXCallHistoryDidChangeNotification";

@interface NXContactInfo : NSObject
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, copy, nullable) NSString *organization;
@property (nonatomic, copy, nullable) NSString *nickname;
@property (nonatomic, copy) NSString *identifier;
@end

@implementation NXContactInfo
@end

@interface NXCallHistoryEngine () {
    dispatch_queue_t _engineQueue;
    NSArray<NXCallRecord *> *_records;
    NSDictionary<NSString *, NXContactInfo *> *_contactExactMap;
    NSDictionary<NSString *, NXContactInfo *> *_contactSuffix11Map;
    NSDictionary<NSString *, NXContactInfo *> *_contactSuffix8Map;
    double _lastDBMtime;
    double _lastWALMtime;
    atomic_uint_fast64_t _searchGeneration;
}

@property (nonatomic, assign, readwrite) NSUInteger totalCount;
@property (nonatomic, assign, readwrite) NSUInteger systemCount;
@property (nonatomic, assign, readwrite) BOOL archiveEnabled;
@property (nonatomic, copy, readwrite) NSString *dataSourceDescription;
@property (nonatomic, copy, readwrite, nullable) NSString *lastErrorMessage;
@property (nonatomic, assign, readwrite) BOOL isLoading;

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
        _records = @[];
        _dataSourceDescription = @"未加载";
        _lastDBMtime = -1;
        _lastWALMtime = -1;
        atomic_init(&_searchGeneration, 0);
    }
    return self;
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

#pragma mark - SQLite Helpers

+ (nullable NSString *)stringFromSQLiteStatement:(sqlite3_stmt *)stmt column:(int)col {
    int colType = sqlite3_column_type(stmt, col);
    if (colType == SQLITE_NULL) {
        return nil;
    }
    if (colType == SQLITE_BLOB) {
        const void *bytes = sqlite3_column_blob(stmt, col);
        int len = sqlite3_column_bytes(stmt, col);
        if (!bytes || len <= 0) {
            return nil;
        }
        const unsigned char *charBytes = (const unsigned char *)bytes;
        while (len > 0 && charBytes[len - 1] == '\0') {
            len--;
        }
        if (len <= 0) {
            return nil;
        }
        NSString *str = [[NSString alloc] initWithBytes:bytes length:(NSUInteger)len encoding:NSUTF8StringEncoding];
        if (!str) {
            str = [[NSString alloc] initWithBytes:bytes length:(NSUInteger)len encoding:NSISOLatin1StringEncoding];
        }
        return str;
    }
    const unsigned char *text = sqlite3_column_text(stmt, col);
    if (!text) {
        return nil;
    }
    return [NSString stringWithUTF8String:(const char *)text];
}

- (NSDictionary<NSNumber *, NSString *> *)loadParticipantHandlesFromDB:(sqlite3 *)db {
    NSMutableDictionary<NSNumber *, NSString *> *map = [NSMutableDictionary dictionary];

    // Check if ZHANDLE table exists
    sqlite3_stmt *tableStmt = NULL;
    NSString *joinTable = nil;
    if (sqlite3_prepare_v2(db, "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE '%REMOTEPARTICIPANTHANDLES' LIMIT 1", -1, &tableStmt, NULL) == SQLITE_OK) {
        if (sqlite3_step(tableStmt) == SQLITE_ROW) {
            joinTable = [NXCallHistoryEngine stringFromSQLiteStatement:tableStmt column:0];
        }
        sqlite3_finalize(tableStmt);
    }
    if (joinTable.length == 0) {
        return map;
    }

    // Inspect columns of joinTable and ZHANDLE
    NSString *callFK = nil;
    NSString *handleFK = nil;
    NSString *pragmaJoin = [NSString stringWithFormat:@"PRAGMA table_info(\"%@\")", joinTable];
    sqlite3_stmt *colStmt = NULL;
    if (sqlite3_prepare_v2(db, pragmaJoin.UTF8String, -1, &colStmt, NULL) == SQLITE_OK) {
        while (sqlite3_step(colStmt) == SQLITE_ROW) {
            NSString *colName = [NXCallHistoryEngine stringFromSQLiteStatement:colStmt column:1];
            if ([colName.uppercaseString containsString:@"CALL"] || [colName.uppercaseString containsString:@"RECORD"]) {
                callFK = colName;
            } else if ([colName.uppercaseString containsString:@"HANDLE"]) {
                handleFK = colName;
            }
        }
        sqlite3_finalize(colStmt);
    }
    if (callFK.length == 0 || handleFK.length == 0) {
        return map;
    }

    BOOL hasZValue = NO;
    BOOL hasZNorm = NO;
    if (sqlite3_prepare_v2(db, "PRAGMA table_info(ZHANDLE)", -1, &colStmt, NULL) == SQLITE_OK) {
        while (sqlite3_step(colStmt) == SQLITE_ROW) {
            NSString *colName = [NXCallHistoryEngine stringFromSQLiteStatement:colStmt column:1];
            if ([colName isEqualToString:@"ZVALUE"]) hasZValue = YES;
            if ([colName isEqualToString:@"ZNORMALIZEDVALUE"]) hasZNorm = YES;
        }
        sqlite3_finalize(colStmt);
    }
    if (!hasZValue && !hasZNorm) {
        return map;
    }

    NSString *valueExpr = hasZValue ? (hasZNorm ? @"COALESCE(h.ZVALUE, h.ZNORMALIZEDVALUE)" : @"h.ZVALUE") : @"h.ZNORMALIZEDVALUE";
    NSString *sql = [NSString stringWithFormat:@"SELECT j.\"%@\", %@ FROM \"%@\" j JOIN ZHANDLE h ON j.\"%@\" = h.Z_PK",
                     callFK, valueExpr, joinTable, handleFK];
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(db, sql.UTF8String, -1, &stmt, NULL) == SQLITE_OK) {
        while (sqlite3_step(stmt) == SQLITE_ROW) {
            int64_t pk = sqlite3_column_int64(stmt, 0);
            NSString *val = [NXCallHistoryEngine stringFromSQLiteStatement:stmt column:1];
            if (val.length > 0 && !map[@(pk)]) {
                map[@(pk)] = val;
            }
        }
        sqlite3_finalize(stmt);
    }
    return map;
}

- (nullable NSArray<NXCallRecord *> *)loadFromSQLiteWithError:(NSString * _Nullable * _Nonnull)outError {
    sqlite3 *db = NULL;
    int rc = sqlite3_open_v2(kCallHistoryDBPath.UTF8String, &db, SQLITE_OPEN_READONLY, NULL);
    if (rc == SQLITE_OK && db) {
        sqlite3_busy_timeout(db, 1000);
    } else {
        if (db) {
            sqlite3_close(db);
            db = NULL;
        }
    }

    // Check table columns; if read fails (e.g., WAL lock / permission), fallback to immutable URI
    NSMutableSet<NSString *> *availableCols = [NSMutableSet set];
    BOOL needsImmutableRetry = (db == NULL);
    if (db) {
        sqlite3_stmt *infoStmt = NULL;
        if (sqlite3_prepare_v2(db, "PRAGMA table_info(ZCALLRECORD)", -1, &infoStmt, NULL) == SQLITE_OK) {
            while (sqlite3_step(infoStmt) == SQLITE_ROW) {
                NSString *colName = [NXCallHistoryEngine stringFromSQLiteStatement:infoStmt column:1];
                if (colName.length > 0) {
                    [availableCols addObject:colName];
                }
            }
            sqlite3_finalize(infoStmt);
        } else {
            needsImmutableRetry = YES;
        }
    }

    if (needsImmutableRetry) {
        if (db) {
            sqlite3_close(db);
            db = NULL;
        }
        [availableCols removeAllObjects];
        NSString *uri = [NSString stringWithFormat:@"file:%@?immutable=1", kCallHistoryDBPath];
        rc = sqlite3_open_v2(uri.UTF8String, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, NULL);
        if (rc != SQLITE_OK || !db) {
            if (outError) {
                *outError = db ? [NSString stringWithUTF8String:sqlite3_errmsg(db)] : @"无法打开 CallHistory.storedata";
            }
            if (db) sqlite3_close(db);
            return nil;
        }
        sqlite3_stmt *infoStmt = NULL;
        if (sqlite3_prepare_v2(db, "PRAGMA table_info(ZCALLRECORD)", -1, &infoStmt, NULL) == SQLITE_OK) {
            while (sqlite3_step(infoStmt) == SQLITE_ROW) {
                NSString *colName = [NXCallHistoryEngine stringFromSQLiteStatement:infoStmt column:1];
                if (colName.length > 0) {
                    [availableCols addObject:colName];
                }
            }
            sqlite3_finalize(infoStmt);
        }
    }

    if (availableCols.count == 0 || ![availableCols containsObject:@"ZDATE"]) {
        if (outError) {
            *outError = @"ZCALLRECORD 表不可读或缺少 ZDATE";
        }
        sqlite3_close(db);
        return nil;
    }

    NSArray<NSString *> *desiredCols = @[
        @"Z_PK", @"ZDATE", @"ZDURATION", @"ZADDRESS", @"ZNAME",
        @"ZORIGINATED", @"ZANSWERED", @"ZCALLTYPE", @"ZLOCATION",
        @"ZSERVICE_PROVIDER", @"ZUNIQUE_ID"
    ];
    NSMutableArray<NSString *> *selectCols = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSNumber *> *colIndex = [NSMutableDictionary dictionary];
    for (NSString *col in desiredCols) {
        if ([availableCols containsObject:col]) {
            colIndex[col] = @(selectCols.count);
            [selectCols addObject:col];
        }
    }

    NSDictionary<NSNumber *, NSString *> *handleMap = [self loadParticipantHandlesFromDB:db];

    NSString *sql = [NSString stringWithFormat:@"SELECT %@ FROM ZCALLRECORD ORDER BY ZDATE DESC",
                     [selectCols componentsJoinedByString:@", "]];
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(db, sql.UTF8String, -1, &stmt, NULL) != SQLITE_OK) {
        if (outError) {
            *outError = [NSString stringWithUTF8String:sqlite3_errmsg(db)];
        }
        sqlite3_close(db);
        return nil;
    }

    int idxPK = colIndex[@"Z_PK"] ? colIndex[@"Z_PK"].intValue : -1;
    int idxDate = colIndex[@"ZDATE"] ? colIndex[@"ZDATE"].intValue : -1;
    int idxDuration = colIndex[@"ZDURATION"] ? colIndex[@"ZDURATION"].intValue : -1;
    int idxAddress = colIndex[@"ZADDRESS"] ? colIndex[@"ZADDRESS"].intValue : -1;
    int idxName = colIndex[@"ZNAME"] ? colIndex[@"ZNAME"].intValue : -1;
    int idxOrig = colIndex[@"ZORIGINATED"] ? colIndex[@"ZORIGINATED"].intValue : -1;
    int idxAns = colIndex[@"ZANSWERED"] ? colIndex[@"ZANSWERED"].intValue : -1;
    int idxCallType = colIndex[@"ZCALLTYPE"] ? colIndex[@"ZCALLTYPE"].intValue : -1;
    int idxLoc = colIndex[@"ZLOCATION"] ? colIndex[@"ZLOCATION"].intValue : -1;
    int idxSvc = colIndex[@"ZSERVICE_PROVIDER"] ? colIndex[@"ZSERVICE_PROVIDER"].intValue : -1;
    int idxUID = colIndex[@"ZUNIQUE_ID"] ? colIndex[@"ZUNIQUE_ID"].intValue : -1;

    NSMutableArray<NXCallRecord *> *results = [NSMutableArray array];
    while (sqlite3_step(stmt) == SQLITE_ROW) {
        NXCallRecord *rec = [[NXCallRecord alloc] init];
        if (idxPK >= 0) rec.pk = sqlite3_column_int64(stmt, idxPK);
        if (idxDate >= 0 && sqlite3_column_type(stmt, idxDate) != SQLITE_NULL) {
            double zdate = sqlite3_column_double(stmt, idxDate);
            rec.date = [NSDate dateWithTimeIntervalSinceReferenceDate:zdate];
        }
        if (idxDuration >= 0) rec.duration = sqlite3_column_double(stmt, idxDuration);

        NSString *addr = (idxAddress >= 0) ? [NXCallHistoryEngine stringFromSQLiteStatement:stmt column:idxAddress] : nil;
        if (addr.length == 0 && idxPK >= 0) {
            addr = handleMap[@(rec.pk)];
        }
        rec.address = addr;
        rec.normalizedDigits = [NXCallRecord normalizeDigits:addr];

        NSString *dbName = (idxName >= 0) ? [NXCallHistoryEngine stringFromSQLiteStatement:stmt column:idxName] : nil;
        NXContactInfo *contact = [self resolveContactForAddress:addr normalizedDigits:rec.normalizedDigits];
        if (contact) {
            rec.displayName = contact.displayName;
            rec.contactIdentifier = contact.identifier;
            rec.organization = contact.organization;
            rec.nickname = contact.nickname;
        } else if (dbName.length > 0) {
            rec.displayName = dbName;
        } else {
            rec.displayName = addr.length > 0 ? addr : @"未知号码";
        }

        int originated = (idxOrig >= 0) ? sqlite3_column_int(stmt, idxOrig) : 0;
        int answered = (idxAns >= 0) ? sqlite3_column_int(stmt, idxAns) : 0;
        if (originated == 1) {
            rec.direction = NXCallDirectionOutgoing;
        } else if (answered == 0) {
            rec.direction = NXCallDirectionMissed;
        } else {
            rec.direction = NXCallDirectionIncoming;
        }

        int callType = (idxCallType >= 0) ? sqlite3_column_int(stmt, idxCallType) : 0;
        rec.serviceProvider = (idxSvc >= 0) ? [NXCallHistoryEngine stringFromSQLiteStatement:stmt column:idxSvc] : nil;
        BOOL isFaceTime = [rec.serviceProvider.lowercaseString containsString:@"facetime"];
        rec.isVideo = (callType == 2 || callType == 4 || (isFaceTime && (callType & 2) != 0));

        rec.location = (idxLoc >= 0) ? [NXCallHistoryEngine stringFromSQLiteStatement:stmt column:idxLoc] : nil;
        rec.uniqueId = (idxUID >= 0) ? [NXCallHistoryEngine stringFromSQLiteStatement:stmt column:idxUID] : nil;

        [rec buildSearchIndex];
        [results addObject:rec];
    }

    sqlite3_finalize(stmt);
    sqlite3_close(db);
    return results;
}

#pragma mark - CHManager Fallback

+ (nullable id)safeValueForObject:(id)obj key:(NSString *)key {
    if (!obj || key.length == 0) return nil;
    SEL sel = NSSelectorFromString(key);
    if ([obj respondsToSelector:sel]) {
        @try {
            return [obj valueForKey:key];
        } @catch (__unused NSException *ex) {
            return nil;
        }
    }
    return nil;
}

- (nullable NSArray<NXCallRecord *> *)loadFromCHManagerWithError:(NSString * _Nullable * _Nonnull)outError {
    dlopen("/System/Library/PrivateFrameworks/CallHistory.framework/CallHistory", RTLD_LAZY);
    Class chManagerCls = NSClassFromString(@"CHManager");
    if (!chManagerCls) {
        if (outError) *outError = @"CHManager 不可用";
        return nil;
    }

    id manager = [[chManagerCls alloc] init];
    if (!manager) {
        if (outError) *outError = @"CHManager 初始化失败";
        return nil;
    }

    NSArray *calls = nil;
    SEL predSel = NSSelectorFromString(@"recentCallsWithPredicate:");
    SEL recentSel = NSSelectorFromString(@"recentCalls");
    if ([manager respondsToSelector:predSel]) {
        calls = ((id (*)(id, SEL, id))objc_msgSend)(manager, predSel, nil);
    } else if ([manager respondsToSelector:recentSel]) {
        calls = ((id (*)(id, SEL))objc_msgSend)(manager, recentSel);
    }

    if (![calls isKindOfClass:[NSArray class]]) {
        if (outError) *outError = @"CHManager 未返回有效记录";
        return nil;
    }

    NSMutableArray<NXCallRecord *> *results = [NSMutableArray arrayWithCapacity:calls.count];
    for (id call in calls) {
        NXCallRecord *rec = [[NXCallRecord alloc] init];
        NSString *addr = [NXCallHistoryEngine safeValueForObject:call key:@"callerId"];
        if (addr.length == 0) {
            NSArray *handles = [NXCallHistoryEngine safeValueForObject:call key:@"remoteParticipantHandles"];
            if ([handles isKindOfClass:[NSArray class]] && handles.count > 0) {
                addr = [NXCallHistoryEngine safeValueForObject:handles.firstObject key:@"value"];
            }
        }
        rec.address = addr;
        rec.normalizedDigits = [NXCallRecord normalizeDigits:addr];

        NSString *dbName = [NXCallHistoryEngine safeValueForObject:call key:@"callerNameForDisplay"];
        NXContactInfo *contact = [self resolveContactForAddress:addr normalizedDigits:rec.normalizedDigits];
        if (contact) {
            rec.displayName = contact.displayName;
            rec.contactIdentifier = contact.identifier;
            rec.organization = contact.organization;
            rec.nickname = contact.nickname;
        } else if (dbName.length > 0) {
            rec.displayName = dbName;
        } else {
            rec.displayName = addr.length > 0 ? addr : @"未知号码";
        }

        id dateVal = [NXCallHistoryEngine safeValueForObject:call key:@"date"];
        if ([dateVal isKindOfClass:[NSDate class]]) {
            rec.date = dateVal;
        }
        id durVal = [NXCallHistoryEngine safeValueForObject:call key:@"duration"];
        if ([durVal respondsToSelector:@selector(doubleValue)]) {
            rec.duration = [durVal doubleValue];
        }

        // CHCallStatus: 1=ConnectedIncoming, 2=ConnectedOutgoing, 4=Missed, 8=Cancelled, 16=AnsweredElsewhere
        unsigned int status = 0;
        id statusVal = [NXCallHistoryEngine safeValueForObject:call key:@"callStatus"];
        if ([statusVal respondsToSelector:@selector(unsignedIntValue)]) {
            status = [statusVal unsignedIntValue];
        }
        if ((status & 2) != 0 || (status & 8) != 0) {
            rec.direction = NXCallDirectionOutgoing;
        } else if ((status & 4) != 0) {
            rec.direction = NXCallDirectionMissed;
        } else {
            rec.direction = NXCallDirectionIncoming;
        }

        unsigned int callType = 0;
        id typeVal = [NXCallHistoryEngine safeValueForObject:call key:@"callType"];
        if ([typeVal respondsToSelector:@selector(unsignedIntValue)]) {
            callType = [typeVal unsignedIntValue];
        }
        rec.serviceProvider = [NXCallHistoryEngine safeValueForObject:call key:@"serviceProvider"];
        BOOL isFaceTime = [rec.serviceProvider.lowercaseString containsString:@"facetime"];
        rec.isVideo = (callType == 2 || callType == 4 || (isFaceTime && (callType & 2) != 0));
        rec.location = [NXCallHistoryEngine safeValueForObject:call key:@"callerIdLocation"];
        rec.uniqueId = [NXCallHistoryEngine safeValueForObject:call key:@"uniqueId"];

        [rec buildSearchIndex];
        [results addObject:rec];
    }

    [results sortUsingComparator:^NSComparisonResult(NXCallRecord *a, NXCallRecord *b) {
        if (!a.date && !b.date) return NSOrderedSame;
        if (!a.date) return NSOrderedDescending;
        if (!b.date) return NSOrderedAscending;
        return [b.date compare:a.date];
    }];

    return results;
}

#pragma mark - Persistent Archive DB

+ (nullable NSString *)fallbackArchivePath {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (docs.length == 0) return nil;
    return [docs stringByAppendingPathComponent:@"nx_call_archive.sqlite"];
}

+ (void)bindOptionalText:(nullable NSString *)text stmt:(sqlite3_stmt *)stmt index:(int)idx {
    if (text.length > 0) {
        sqlite3_bind_text(stmt, idx, text.UTF8String, -1, SQLITE_TRANSIENT);
    } else {
        sqlite3_bind_null(stmt, idx);
    }
}

- (nullable sqlite3 *)openArchiveDatabase {
    NSArray<NSString *> *candidates = @[kArchivePrimaryPath];
    NSString *fallback = [NXCallHistoryEngine fallbackArchivePath];
    if (fallback.length > 0) {
        candidates = @[kArchivePrimaryPath, fallback];
    }

    const char *schemaSQL =
        "PRAGMA journal_mode=WAL;"
        "CREATE TABLE IF NOT EXISTS nx_call_archive ("
        "  unique_key TEXT PRIMARY KEY,"
        "  z_pk INTEGER,"
        "  unique_id TEXT,"
        "  z_date REAL NOT NULL,"
        "  duration REAL,"
        "  address TEXT,"
        "  db_name TEXT,"
        "  direction INTEGER,"
        "  is_video INTEGER,"
        "  location TEXT,"
        "  service_provider TEXT"
        ");"
        "CREATE INDEX IF NOT EXISTS idx_nx_call_date ON nx_call_archive(z_date DESC);";

    for (NSString *path in candidates) {
        NSString *dir = [path stringByDeletingLastPathComponent];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];

        sqlite3 *db = NULL;
        int rc = sqlite3_open_v2(path.UTF8String, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, NULL);
        if (rc == SQLITE_OK && db) {
            sqlite3_busy_timeout(db, 1500);
            if (sqlite3_exec(db, schemaSQL, NULL, NULL, NULL) == SQLITE_OK) {
                return db;
            }
        }
        if (db) {
            sqlite3_close(db);
        }
    }
    return NULL;
}

- (nullable NSArray<NXCallRecord *> *)syncAndLoadArchiveWithSystemRecords:(nullable NSArray<NXCallRecord *> *)systemRecords {
    sqlite3 *db = [self openArchiveDatabase];
    if (!db) {
        return nil;
    }

    if (systemRecords.count > 0) {
        if (sqlite3_exec(db, "BEGIN IMMEDIATE;", NULL, NULL, NULL) == SQLITE_OK) {
            const char *upsertSQL =
                "INSERT INTO nx_call_archive "
                "(unique_key, z_pk, unique_id, z_date, duration, address, db_name, direction, is_video, location, service_provider) "
                "VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11) "
                "ON CONFLICT(unique_key) DO UPDATE SET "
                "  duration = MAX(COALESCE(duration, 0), COALESCE(excluded.duration, 0)),"
                "  db_name = COALESCE(NULLIF(db_name, ''), excluded.db_name),"
                "  location = COALESCE(NULLIF(location, ''), excluded.location);";

            sqlite3_stmt *stmt = NULL;
            if (sqlite3_prepare_v2(db, upsertSQL, -1, &stmt, NULL) == SQLITE_OK) {
                for (NXCallRecord *rec in systemRecords) {
                    double zdate = rec.date ? rec.date.timeIntervalSinceReferenceDate : 0.0;
                    NSString *uKey = rec.uniqueId.length > 0
                        ? rec.uniqueId
                        : [NSString stringWithFormat:@"%.3f_%@_%ld", zdate, rec.address ?: @"", (long)rec.direction];

                    sqlite3_bind_text(stmt, 1, uKey.UTF8String, -1, SQLITE_TRANSIENT);
                    sqlite3_bind_int64(stmt, 2, rec.pk);
                    [NXCallHistoryEngine bindOptionalText:rec.uniqueId stmt:stmt index:3];
                    sqlite3_bind_double(stmt, 4, zdate);
                    sqlite3_bind_double(stmt, 5, rec.duration);
                    [NXCallHistoryEngine bindOptionalText:rec.address stmt:stmt index:6];
                    [NXCallHistoryEngine bindOptionalText:rec.displayName stmt:stmt index:7];
                    sqlite3_bind_int(stmt, 8, (int)rec.direction);
                    sqlite3_bind_int(stmt, 9, rec.isVideo ? 1 : 0);
                    [NXCallHistoryEngine bindOptionalText:rec.location stmt:stmt index:10];
                    [NXCallHistoryEngine bindOptionalText:rec.serviceProvider stmt:stmt index:11];

                    sqlite3_step(stmt);
                    sqlite3_reset(stmt);
                    sqlite3_clear_bindings(stmt);
                }
                sqlite3_finalize(stmt);
            }
            sqlite3_exec(db, "COMMIT;", NULL, NULL, NULL);
        }
    }

    const char *selectSQL =
        "SELECT z_pk, unique_id, z_date, duration, address, db_name, direction, is_video, location, service_provider "
        "FROM nx_call_archive ORDER BY z_date DESC;";
    sqlite3_stmt *qStmt = NULL;
    NSMutableArray<NXCallRecord *> *archived = nil;
    if (sqlite3_prepare_v2(db, selectSQL, -1, &qStmt, NULL) == SQLITE_OK) {
        archived = [NSMutableArray array];
        while (sqlite3_step(qStmt) == SQLITE_ROW) {
            NXCallRecord *rec = [[NXCallRecord alloc] init];
            rec.pk = sqlite3_column_int64(qStmt, 0);
            rec.uniqueId = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:1];
            double zdate = sqlite3_column_double(qStmt, 2);
            if (zdate > 0) {
                rec.date = [NSDate dateWithTimeIntervalSinceReferenceDate:zdate];
            }
            rec.duration = sqlite3_column_double(qStmt, 3);
            rec.address = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:4];
            rec.normalizedDigits = [NXCallRecord normalizeDigits:rec.address];

            NSString *dbName = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:5];
            NXContactInfo *contact = [self resolveContactForAddress:rec.address normalizedDigits:rec.normalizedDigits];
            if (contact) {
                rec.displayName = contact.displayName;
                rec.contactIdentifier = contact.identifier;
                rec.organization = contact.organization;
                rec.nickname = contact.nickname;
            } else if (dbName.length > 0) {
                rec.displayName = dbName;
            } else {
                rec.displayName = rec.address.length > 0 ? rec.address : @"未知号码";
            }

            int dir = sqlite3_column_int(qStmt, 6);
            if (dir == NXCallDirectionOutgoing) {
                rec.direction = NXCallDirectionOutgoing;
            } else if (dir == NXCallDirectionMissed) {
                rec.direction = NXCallDirectionMissed;
            } else {
                rec.direction = NXCallDirectionIncoming;
            }
            rec.isVideo = (sqlite3_column_int(qStmt, 7) != 0);
            rec.location = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:8];
            rec.serviceProvider = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:9];

            [rec buildSearchIndex];
            [archived addObject:rec];
        }
        sqlite3_finalize(qStmt);
    }

    sqlite3_close(db);
    return archived;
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

- (void)loadSynchronouslyIfNeededForce:(BOOL)force {
    double dbMtime = [NXCallHistoryEngine mtimeForPath:kCallHistoryDBPath];
    double walMtime = [NXCallHistoryEngine mtimeForPath:kCallHistoryWALPath];

    if (!force && _records.count > 0 && dbMtime == _lastDBMtime && walMtime == _lastWALMtime) {
        return;
    }

    self.isLoading = YES;
    [self loadContactsIfAuthorized];

    NSString *sqliteErr = nil;
    NSString *sourceDesc = @"CallHistoryDB";
    NSArray<NXCallRecord *> *systemRecords = [self loadFromSQLiteWithError:&sqliteErr];

    NSString *chErr = nil;
    if (systemRecords.count == 0) {
        NSArray<NXCallRecord *> *fallback = [self loadFromCHManagerWithError:&chErr];
        if (fallback.count > 0) {
            systemRecords = fallback;
            sourceDesc = @"CHManager";
        }
    }

    self.systemCount = systemRecords.count;
    NSArray<NXCallRecord *> *archived = [self syncAndLoadArchiveWithSystemRecords:systemRecords];

    if (archived != nil && (archived.count > 0 || systemRecords != nil)) {
        _records = archived;
        _lastDBMtime = dbMtime;
        _lastWALMtime = walMtime;
        self.archiveEnabled = YES;
        self.totalCount = archived.count;
        self.dataSourceDescription = @"永久归档";
        self.lastErrorMessage = nil;
        self.isLoading = NO;
        return;
    }

    self.archiveEnabled = NO;
    if (systemRecords.count > 0) {
        _records = systemRecords;
        _lastDBMtime = dbMtime;
        _lastWALMtime = walMtime;
        self.totalCount = systemRecords.count;
        self.dataSourceDescription = sourceDesc;
        self.lastErrorMessage = nil;
    } else if (systemRecords != nil) {
        _records = @[];
        _lastDBMtime = dbMtime;
        _lastWALMtime = walMtime;
        self.totalCount = 0;
        self.dataSourceDescription = sourceDesc;
        self.lastErrorMessage = nil;
    } else {
        self.lastErrorMessage = sqliteErr ?: chErr;
    }
    self.isLoading = NO;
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
    uint64_t gen = atomic_fetch_add_explicit(&_searchGeneration, 1, memory_order_relaxed) + 1;
    NSString *trimmed = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";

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
            if (scope == NXCallSearchScopeAll) {
                [matched addObjectsFromArray:allRecords];
            } else {
                for (NXCallRecord *rec in allRecords) {
                    if ([NXCallHistoryEngine record:rec matchesScope:scope]) {
                        [matched addObject:rec];
                    }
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

            for (NXCallRecord *rec in allRecords) {
                if ((matched.count & 0xFF) == 0 &&
                    atomic_load_explicit(&self->_searchGeneration, memory_order_relaxed) != gen) {
                    return;
                }
                if (![NXCallHistoryEngine record:rec matchesScope:scope]) {
                    continue;
                }
                if ([NXCallHistoryEngine record:rec matchesTokens:tokens digitTokens:digitTokens]) {
                    [matched addObject:rec];
                }
            }
        }

        NSString *statusText = nil;
        if (self.lastErrorMessage.length > 0 && total == 0) {
            statusText = [NSString stringWithFormat:@"读取失败: %@", self.lastErrorMessage];
        } else if (self.archiveEnabled && total > self.systemCount) {
            statusText = [NSString stringWithFormat:@"找到 %lu 条结果 · 共 %lu 条（永久归档，系统 %lu 条）",
                          (unsigned long)matched.count,
                          (unsigned long)total,
                          (unsigned long)self.systemCount];
        } else if (self.archiveEnabled) {
            statusText = [NSString stringWithFormat:@"找到 %lu 条结果 · 共 %lu 条（永久归档）",
                          (unsigned long)matched.count,
                          (unsigned long)total];
        } else {
            statusText = [NSString stringWithFormat:@"找到 %lu 条结果 · 共 %lu 条（%@）",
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
    dispatch_async(_engineQueue, ^{
        [self loadSynchronouslyIfNeededForce:NO];
        NSArray<NXCallRecord *> *snapshot = [self->_records copy] ?: @[];
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(snapshot);
            });
        }
    });
}

#pragma mark - Delete By Phone Number

+ (void)targetKeysForAddress:(nullable NSString *)address
                outDigitsKey:(NSString * _Nullable * _Nonnull)outDigitsKey
             outLowerAddress:(NSString * _Nullable * _Nonnull)outLowerAddress {
    NSString *digits = [NXCallRecord normalizeDigits:address];
    if (digits.length > 0) {
        NSString *stripped = [NXCallRecord stripChinaPrefix:digits];
        *outDigitsKey = stripped.length > 0 ? stripped : digits;
        *outLowerAddress = nil;
    } else if (address.length > 0) {
        *outDigitsKey = nil;
        *outLowerAddress = address.lowercaseString;
    } else {
        *outDigitsKey = nil;
        *outLowerAddress = nil;
    }
}

+ (BOOL)address:(nullable NSString *)candidate
matchesDigitsKey:(nullable NSString *)targetDigitsKey
   lowerAddress:(nullable NSString *)targetLowerAddress {
    if (targetDigitsKey.length > 0) {
        NSString *candDigits = [NXCallRecord normalizeDigits:candidate];
        if (candDigits.length == 0) return NO;
        NSString *candKey = [NXCallRecord stripChinaPrefix:candDigits];
        if (candKey.length == 0) candKey = candDigits;
        return [candKey isEqualToString:targetDigitsKey];
    }
    if (targetLowerAddress.length > 0) {
        return candidate.length > 0 && [candidate.lowercaseString isEqualToString:targetLowerAddress];
    }
    return NO;
}

- (void)countRecordsForAddress:(NSString *)address
                    completion:(void (^)(NSUInteger count))completion {
    dispatch_async(_engineQueue, ^{
        [self loadSynchronouslyIfNeededForce:NO];
        NSString *targetDigitsKey = nil;
        NSString *targetLowerAddress = nil;
        [NXCallHistoryEngine targetKeysForAddress:address
                                     outDigitsKey:&targetDigitsKey
                                  outLowerAddress:&targetLowerAddress];
        NSUInteger count = 0;
        if (targetDigitsKey.length > 0 || targetLowerAddress.length > 0) {
            for (NXCallRecord *rec in self->_records) {
                if ([NXCallHistoryEngine address:rec.address
                                matchesDigitsKey:targetDigitsKey
                                    lowerAddress:targetLowerAddress]) {
                    count += 1;
                }
            }
        }
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(count);
            });
        }
    });
}

- (NSUInteger)deleteSystemCallsMatchingDigitsKey:(nullable NSString *)targetDigitsKey
                                    lowerAddress:(nullable NSString *)targetLowerAddress
                                       uniqueIds:(NSSet<NSString *> *)uniqueIds
                                           error:(NSString * _Nullable * _Nonnull)outError {
    dlopen("/System/Library/PrivateFrameworks/CallHistory.framework/CallHistory", RTLD_LAZY);
    Class mgrCls = objc_getClass("CHManager");
    if (!mgrCls) {
        *outError = @"CHManager 不可用";
        return 0;
    }

    id mgr = [[mgrCls alloc] init];
    if (!mgr) {
        *outError = @"CHManager 初始化失败";
        return 0;
    }

    @try {
        [mgr setValue:@YES forKey:@"showsFaceTimeAudioCalls"];
    } @catch (__unused NSException *ex) {}
    @try {
        [mgr setValue:@YES forKey:@"showsFaceTimeVideoCalls"];
    } @catch (__unused NSException *ex) {}
    @try {
        [mgr setValue:@YES forKey:@"showsTelephonyCalls"];
    } @catch (__unused NSException *ex) {}
    @try {
        [mgr setValue:nil forKey:@"coalescingStrategy"];
    } @catch (__unused NSException *ex) {}

    NSArray *calls = nil;
    @try {
        SEL sel = NSSelectorFromString(@"recentCalls");
        if ([mgr respondsToSelector:sel]) {
            calls = ((id (*)(id, SEL))objc_msgSend)(mgr, sel);
        }
    } @catch (NSException *ex) {
        *outError = ex.reason ?: @"读取系统通话记录失败";
        return 0;
    }

    if (![calls isKindOfClass:[NSArray class]] || calls.count == 0) {
        return 0;
    }

    NSMutableArray *toDelete = [NSMutableArray array];
    for (id call in calls) {
        BOOL matched = NO;
        NSString *uid = [NXCallHistoryEngine safeValueForObject:call key:@"uniqueId"];
        if (uid.length > 0 && [uniqueIds containsObject:uid]) {
            matched = YES;
        }
        if (!matched) {
            NSString *callerId = [NXCallHistoryEngine safeValueForObject:call key:@"callerId"];
            if ([NXCallHistoryEngine address:callerId matchesDigitsKey:targetDigitsKey lowerAddress:targetLowerAddress]) {
                matched = YES;
            }
        }
        if (!matched) {
            id handles = [NXCallHistoryEngine safeValueForObject:call key:@"remoteParticipantHandles"];
            if ([handles conformsToProtocol:@protocol(NSFastEnumeration)]) {
                for (id handle in handles) {
                    NSString *val = [NXCallHistoryEngine safeValueForObject:handle key:@"value"];
                    if ([NXCallHistoryEngine address:val matchesDigitsKey:targetDigitsKey lowerAddress:targetLowerAddress]) {
                        matched = YES;
                        break;
                    }
                }
            }
        }
        if (matched) {
            [toDelete addObject:call];
        }
    }

    if (toDelete.count == 0) {
        return 0;
    }

    @try {
        SEL deleteSyncSel = NSSelectorFromString(@"deleteTheseCallsSync:");
        SEL deleteAsyncSel = NSSelectorFromString(@"deleteTheseCalls:");
        SEL deleteOneSel = NSSelectorFromString(@"deleteCall:");
        if ([mgr respondsToSelector:deleteSyncSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(mgr, deleteSyncSel, toDelete);
        } else if ([mgr respondsToSelector:deleteAsyncSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(mgr, deleteAsyncSel, toDelete);
        } else if ([mgr respondsToSelector:deleteOneSel]) {
            for (id call in toDelete) {
                ((void (*)(id, SEL, id))objc_msgSend)(mgr, deleteOneSel, call);
            }
        } else {
            *outError = @"CHManager 不支持删除接口";
            return 0;
        }
    } @catch (NSException *ex) {
        *outError = ex.reason ?: @"删除系统通话记录异常";
        return 0;
    }

    return toDelete.count;
}

- (NSUInteger)deleteArchiveRecordsMatchingDigitsKey:(nullable NSString *)targetDigitsKey
                                       lowerAddress:(nullable NSString *)targetLowerAddress
                                          uniqueIds:(NSSet<NSString *> *)uniqueIds {
    sqlite3 *db = [self openArchiveDatabase];
    if (!db) return 0;

    NSMutableArray<NSString *> *keysToDelete = [NSMutableArray array];
    sqlite3_stmt *qStmt = NULL;
    if (sqlite3_prepare_v2(db, "SELECT unique_key, unique_id, address FROM nx_call_archive;", -1, &qStmt, NULL) == SQLITE_OK) {
        while (sqlite3_step(qStmt) == SQLITE_ROW) {
            NSString *uKey = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:0];
            NSString *uId = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:1];
            NSString *addr = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:2];
            if (uKey.length == 0) continue;

            BOOL matched = (uId.length > 0 && [uniqueIds containsObject:uId]) ||
                           [NXCallHistoryEngine address:addr matchesDigitsKey:targetDigitsKey lowerAddress:targetLowerAddress];
            if (matched) {
                [keysToDelete addObject:uKey];
            }
        }
        sqlite3_finalize(qStmt);
    }

    NSUInteger deleted = 0;
    if (keysToDelete.count > 0 && sqlite3_exec(db, "BEGIN IMMEDIATE;", NULL, NULL, NULL) == SQLITE_OK) {
        sqlite3_stmt *delStmt = NULL;
        if (sqlite3_prepare_v2(db, "DELETE FROM nx_call_archive WHERE unique_key = ?1;", -1, &delStmt, NULL) == SQLITE_OK) {
            for (NSString *key in keysToDelete) {
                sqlite3_bind_text(delStmt, 1, key.UTF8String, -1, SQLITE_TRANSIENT);
                if (sqlite3_step(delStmt) == SQLITE_DONE) {
                    deleted += 1;
                }
                sqlite3_reset(delStmt);
                sqlite3_clear_bindings(delStmt);
            }
            sqlite3_finalize(delStmt);
        }
        sqlite3_exec(db, "COMMIT;", NULL, NULL, NULL);
    }

    sqlite3_close(db);
    return deleted;
}

- (void)deleteAllRecordsForAddress:(NSString *)address
                        completion:(nullable void (^)(NSUInteger deletedCount, NSString * _Nullable errorMessage))completion {
    dispatch_async(_engineQueue, ^{
        [self loadSynchronouslyIfNeededForce:NO];

        NSString *targetDigitsKey = nil;
        NSString *targetLowerAddress = nil;
        [NXCallHistoryEngine targetKeysForAddress:address
                                     outDigitsKey:&targetDigitsKey
                                  outLowerAddress:&targetLowerAddress];

        if (targetDigitsKey.length == 0 && targetLowerAddress.length == 0) {
            if (completion) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(0, @"无效的电话号码");
                });
            }
            return;
        }

        NSMutableSet<NSString *> *matchedUniqueIds = [NSMutableSet set];
        NSMutableArray<NXCallRecord *> *remaining = [NSMutableArray arrayWithCapacity:self->_records.count];
        NSUInteger memoryRemoved = 0;

        for (NXCallRecord *rec in self->_records) {
            if ([NXCallHistoryEngine address:rec.address
                            matchesDigitsKey:targetDigitsKey
                                lowerAddress:targetLowerAddress]) {
                if (rec.uniqueId.length > 0) {
                    [matchedUniqueIds addObject:rec.uniqueId];
                }
                memoryRemoved += 1;
            } else {
                [remaining addObject:rec];
            }
        }

        NSString *sysErr = nil;
        NSUInteger sysDeleted = [self deleteSystemCallsMatchingDigitsKey:targetDigitsKey
                                                            lowerAddress:targetLowerAddress
                                                               uniqueIds:matchedUniqueIds
                                                                   error:&sysErr];
        NSUInteger archiveDeleted = [self deleteArchiveRecordsMatchingDigitsKey:targetDigitsKey
                                                                   lowerAddress:targetLowerAddress
                                                                      uniqueIds:matchedUniqueIds];

        self->_records = remaining;
        self.totalCount = remaining.count;
        if (self.systemCount >= sysDeleted) {
            self.systemCount -= sysDeleted;
        } else {
            self.systemCount = 0;
        }
        self->_lastDBMtime = [NXCallHistoryEngine mtimeForPath:kCallHistoryDBPath];
        self->_lastWALMtime = [NXCallHistoryEngine mtimeForPath:kCallHistoryWALPath];

        NSUInteger finalDeleted = MAX(memoryRemoved, MAX(sysDeleted, archiveDeleted));
        dispatch_async(dispatch_get_main_queue(), ^{
            if (finalDeleted > 0) {
                [[NSNotificationCenter defaultCenter] postNotificationName:NXCallHistoryDidChangeNotification object:self];
            }
            if (completion) {
                completion(finalDeleted, sysErr);
            }
        });
    });
}

@end
