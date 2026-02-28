#import "NXCallHistoryEngine_Private.h"
#import <dlfcn.h>
#import <objc/message.h>

@implementation NXCallHistoryEngine (Storage)

#pragma mark - SQLite Helpers

+ (nullable NSString *)uuidStringFromSQLiteStatement:(sqlite3_stmt *)stmt column:(int)col {
    int colType = sqlite3_column_type(stmt, col);
    if (colType == SQLITE_NULL) {
        return nil;
    }
    if (colType == SQLITE_BLOB) {
        const void *bytes = sqlite3_column_blob(stmt, col);
        int len = sqlite3_column_bytes(stmt, col);
        if (bytes && len == 16) {
            NSUUID *uuid = [[NSUUID alloc] initWithUUIDBytes:bytes];
            return uuid.UUIDString.uppercaseString;
        }
        NSString *s = [NXCallHistoryEngine stringFromSQLiteStatement:stmt column:col];
        return s.length > 0 ? s.uppercaseString : nil;
    }
    NSString *s = [NXCallHistoryEngine stringFromSQLiteStatement:stmt column:col];
    return s.length > 0 ? s.uppercaseString : nil;
}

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
    int rc = sqlite3_open_v2(kNXCallHistoryDBPath.UTF8String, &db, SQLITE_OPEN_READONLY, NULL);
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
        NSString *uri = [NSString stringWithFormat:@"file:%@?immutable=1", kNXCallHistoryDBPath];
        rc = sqlite3_open_v2(uri.UTF8String, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, NULL);
        if (rc != SQLITE_OK || !db) {
            if (outError) {
                *outError = db ? [NSString stringWithUTF8String:sqlite3_errmsg(db)] : NXLoc(@"无法打开 CallHistory.storedata", @"Failed to open CallHistory.storedata");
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
            *outError = NXLoc(@"ZCALLRECORD 表不可读或缺少 ZDATE", @"ZCALLRECORD table unreadable or missing ZDATE");
        }
        sqlite3_close(db);
        return nil;
    }

    NSArray<NSString *> *desiredCols = @[
        @"Z_PK", @"ZDATE", @"ZDURATION", @"ZADDRESS", @"ZNAME",
        @"ZORIGINATED", @"ZANSWERED", @"ZCALLTYPE", @"ZLOCATION",
        @"ZSERVICE_PROVIDER", @"ZUNIQUE_ID",
        @"ZLOCALPARTICIPANTUUID", @"ZOUTGOINGLOCALPARTICIPANTUUID",
        @"ZLOCAL_PARTICIPANT_UUID", @"ZOUTGOING_LOCAL_PARTICIPANT_UUID"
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
    int idxLocalUUID = colIndex[@"ZLOCALPARTICIPANTUUID"] ? colIndex[@"ZLOCALPARTICIPANTUUID"].intValue
                     : (colIndex[@"ZLOCAL_PARTICIPANT_UUID"] ? colIndex[@"ZLOCAL_PARTICIPANT_UUID"].intValue : -1);
    int idxOutUUID = colIndex[@"ZOUTGOINGLOCALPARTICIPANTUUID"] ? colIndex[@"ZOUTGOINGLOCALPARTICIPANTUUID"].intValue
                   : (colIndex[@"ZOUTGOING_LOCAL_PARTICIPANT_UUID"] ? colIndex[@"ZOUTGOING_LOCAL_PARTICIPANT_UUID"].intValue : -1);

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
        rec.rawDBName = dbName;
        NXContactInfo *contact = [self resolveContactForAddress:addr normalizedDigits:rec.normalizedDigits];
        if (contact) {
            rec.displayName = contact.displayName;
            rec.contactIdentifier = contact.identifier;
            rec.organization = contact.organization;
            rec.nickname = contact.nickname;
        } else if (dbName.length > 0) {
            rec.displayName = dbName;
        } else {
            rec.displayName = addr.length > 0 ? addr : NXUnknownNumberTitle();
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

        NSString *localUUID = (idxLocalUUID >= 0) ? [NXCallHistoryEngine uuidStringFromSQLiteStatement:stmt column:idxLocalUUID] : nil;
        NSString *outUUID = (idxOutUUID >= 0) ? [NXCallHistoryEngine uuidStringFromSQLiteStatement:stmt column:idxOutUUID] : nil;
        rec.simUUID = [self preferredSIMUUIDFromLocalUUID:localUUID outgoingUUID:outUUID];
        [self applySIMInfoToRecord:rec];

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
        if (outError) *outError = NXLoc(@"CHManager 不可用", @"CHManager unavailable");
        return nil;
    }

    id manager = [[chManagerCls alloc] init];
    if (!manager) {
        if (outError) *outError = NXLoc(@"CHManager 初始化失败", @"Failed to initialize CHManager");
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
        if (outError) *outError = NXLoc(@"CHManager 未返回有效记录", @"CHManager returned no valid records");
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
        rec.rawDBName = (dbName.length > 0 && ![dbName isEqualToString:addr]) ? dbName : nil;
        NXContactInfo *contact = [self resolveContactForAddress:addr normalizedDigits:rec.normalizedDigits];
        if (contact) {
            rec.displayName = contact.displayName;
            rec.contactIdentifier = contact.identifier;
            rec.organization = contact.organization;
            rec.nickname = contact.nickname;
        } else if (dbName.length > 0) {
            rec.displayName = dbName;
        } else {
            rec.displayName = addr.length > 0 ? addr : NXUnknownNumberTitle();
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

        NSString *localUUID = [NXCallHistoryEngine normalizedUUIDString:[NXCallHistoryEngine safeValueForObject:call key:@"localParticipantUUID"]];
        NSString *outUUID = [NXCallHistoryEngine normalizedUUIDString:[NXCallHistoryEngine safeValueForObject:call key:@"outgoingLocalParticipantUUID"]];
        rec.simUUID = [self preferredSIMUUIDFromLocalUUID:localUUID outgoingUUID:outUUID];
        [self applySIMInfoToRecord:rec];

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
    NSArray<NSString *> *candidates = nil;
    NSString *overridePath = [NSProcessInfo processInfo].environment[@"NX_CALLSEARCH_ARCHIVE_PATH"];
    if (overridePath.length > 0) {
        candidates = @[overridePath];
    } else {
        NSString *fallback = [NXCallHistoryEngine fallbackArchivePath];
        candidates = (fallback.length > 0) ? @[kNXArchivePrimaryPath, fallback] : @[kNXArchivePrimaryPath];
    }

    static os_unfair_lock schemaLock = OS_UNFAIR_LOCK_INIT;
    static NSMutableSet<NSString *> *initializedPaths = nil;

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
        "  service_provider TEXT,"
        "  sim_uuid TEXT,"
        "  sim_label TEXT,"
        "  sim_short_label TEXT"
        ");"
        "CREATE INDEX IF NOT EXISTS idx_nx_call_date ON nx_call_archive(z_date DESC);"
        "CREATE INDEX IF NOT EXISTS idx_nx_call_unique_id ON nx_call_archive(unique_id);";

    for (NSString *path in candidates) {
        NSString *dir = [path stringByDeletingLastPathComponent];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];

        BOOL fileExisted = [[NSFileManager defaultManager] fileExistsAtPath:path];
        sqlite3 *db = NULL;
        int rc = sqlite3_open_v2(path.UTF8String, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, NULL);
        if (rc == SQLITE_OK && db) {
            sqlite3_busy_timeout(db, 1500);

            os_unfair_lock_lock(&schemaLock);
            BOOL alreadyInit = fileExisted && [initializedPaths containsObject:path];
            os_unfair_lock_unlock(&schemaLock);

            if (alreadyInit) {
                return db;
            }

            if (sqlite3_exec(db, schemaSQL, NULL, NULL, NULL) == SQLITE_OK) {
                // Smoothly migrate existing archive DBs lacking dual-SIM columns
                sqlite3_exec(db, "ALTER TABLE nx_call_archive ADD COLUMN sim_uuid TEXT;", NULL, NULL, NULL);
                sqlite3_exec(db, "ALTER TABLE nx_call_archive ADD COLUMN sim_label TEXT;", NULL, NULL, NULL);
                sqlite3_exec(db, "ALTER TABLE nx_call_archive ADD COLUMN sim_short_label TEXT;", NULL, NULL, NULL);
                os_unfair_lock_lock(&schemaLock);
                if (!initializedPaths) {
                    initializedPaths = [NSMutableSet set];
                }
                [initializedPaths addObject:path];
                os_unfair_lock_unlock(&schemaLock);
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

    if (systemRecords.count > 0 && sqlite3_exec(db, "BEGIN IMMEDIATE;", NULL, NULL, NULL) == SQLITE_OK) {
        const char *upsertSQL =
            "INSERT INTO nx_call_archive "
            "(unique_key, z_pk, unique_id, z_date, duration, address, db_name, direction, is_video, location, service_provider, sim_uuid, sim_label, sim_short_label) "
            "VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14) "
            "ON CONFLICT(unique_key) DO UPDATE SET "
            "  duration = MAX(COALESCE(nx_call_archive.duration, 0), COALESCE(excluded.duration, 0)),"
            "  db_name = COALESCE(NULLIF(nx_call_archive.db_name, ''), excluded.db_name),"
            "  location = COALESCE(NULLIF(nx_call_archive.location, ''), excluded.location),"
            "  sim_uuid = COALESCE(NULLIF(excluded.sim_uuid, ''), nx_call_archive.sim_uuid),"
            "  sim_label = COALESCE(NULLIF(excluded.sim_label, ''), nx_call_archive.sim_label),"
            "  sim_short_label = COALESCE(NULLIF(excluded.sim_short_label, ''), nx_call_archive.sim_short_label) "
            "WHERE COALESCE(excluded.duration, 0) > COALESCE(nx_call_archive.duration, 0) + 0.01 "
            "   OR ((nx_call_archive.db_name IS NULL OR nx_call_archive.db_name = '') AND excluded.db_name IS NOT NULL AND excluded.db_name != '') "
            "   OR ((nx_call_archive.location IS NULL OR nx_call_archive.location = '') AND excluded.location IS NOT NULL AND excluded.location != '') "
            "   OR ((nx_call_archive.sim_uuid IS NULL OR nx_call_archive.sim_uuid = '') AND excluded.sim_uuid IS NOT NULL AND excluded.sim_uuid != '') "
            "   OR (excluded.sim_label IS NOT NULL AND excluded.sim_label != '' AND COALESCE(nx_call_archive.sim_label, '') != excluded.sim_label) "
            "   OR (excluded.sim_short_label IS NOT NULL AND excluded.sim_short_label != '' AND COALESCE(nx_call_archive.sim_short_label, '') != excluded.sim_short_label);";

        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(db, upsertSQL, -1, &stmt, NULL) == SQLITE_OK) {
            for (NXCallRecord *rec in systemRecords) {
                double zdate = rec.date ? rec.date.timeIntervalSinceReferenceDate : 0.0;
                NSString *uKey = [rec archiveUniqueKey];

                sqlite3_bind_text(stmt, 1, uKey.UTF8String, -1, SQLITE_TRANSIENT);
                sqlite3_bind_int64(stmt, 2, rec.pk);
                [NXCallHistoryEngine bindOptionalText:rec.uniqueId stmt:stmt index:3];
                sqlite3_bind_double(stmt, 4, zdate);
                sqlite3_bind_double(stmt, 5, rec.duration);
                [NXCallHistoryEngine bindOptionalText:rec.address stmt:stmt index:6];
                [NXCallHistoryEngine bindOptionalText:rec.rawDBName stmt:stmt index:7];
                sqlite3_bind_int(stmt, 8, (int)rec.direction);
                sqlite3_bind_int(stmt, 9, rec.isVideo ? 1 : 0);
                [NXCallHistoryEngine bindOptionalText:rec.location stmt:stmt index:10];
                [NXCallHistoryEngine bindOptionalText:rec.serviceProvider stmt:stmt index:11];
                [NXCallHistoryEngine bindOptionalText:rec.simUUID stmt:stmt index:12];
                [NXCallHistoryEngine bindOptionalText:rec.simLabel stmt:stmt index:13];
                [NXCallHistoryEngine bindOptionalText:rec.simShortLabel stmt:stmt index:14];

                sqlite3_step(stmt);
                sqlite3_reset(stmt);
                sqlite3_clear_bindings(stmt);
            }
            sqlite3_finalize(stmt);
            sqlite3_exec(db, "COMMIT;", NULL, NULL, NULL);
        } else {
            sqlite3_exec(db, "ROLLBACK;", NULL, NULL, NULL);
        }
    }

    const char *selectSQL =
        "SELECT z_pk, unique_id, z_date, duration, address, db_name, direction, is_video, location, service_provider, sim_uuid, sim_label, sim_short_label "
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
            rec.rawDBName = dbName;
            NXContactInfo *contact = [self resolveContactForAddress:rec.address normalizedDigits:rec.normalizedDigits];
            if (contact) {
                rec.displayName = contact.displayName;
                rec.contactIdentifier = contact.identifier;
                rec.organization = contact.organization;
                rec.nickname = contact.nickname;
            } else if (dbName.length > 0) {
                rec.displayName = dbName;
            } else {
                rec.displayName = rec.address.length > 0 ? rec.address : NXUnknownNumberTitle();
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
            rec.simUUID = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:10];
            rec.simLabel = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:11];
            rec.simShortLabel = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:12];
            [self applySIMInfoToRecord:rec];

            [archived addObject:rec];
        }
        sqlite3_finalize(qStmt);
    }

    sqlite3_close(db);
    return archived;
}

@end

@implementation NXCallHistoryEngine (Import)

- (void)importRecordsIntoArchive:(NSArray<NXCallRecord *> *)records
                      completion:(nullable void (^)(NSUInteger importedCount, NSString * _Nullable errorMessage))completion {
    if (records.count == 0) {
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(0, nil);
            });
        }
        return;
    }

    NSArray<NXCallRecord *> *batch = [records copy];
    dispatch_async(_engineQueue, ^{
        sqlite3 *db = [self openArchiveDatabase];
        if (!db) {
            if (completion) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(0, NXLoc(@"无法打开归档数据库", @"Failed to open archive database"));
                });
            }
            return;
        }

        NSUInteger affected = 0;
        NSString *errMsg = nil;
        if (sqlite3_exec(db, "BEGIN IMMEDIATE;", NULL, NULL, NULL) == SQLITE_OK) {
            const char *upsertSQL =
                "INSERT INTO nx_call_archive "
                "(unique_key, z_pk, unique_id, z_date, duration, address, db_name, direction, is_video, location, service_provider, sim_uuid, sim_label, sim_short_label) "
                "VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14) "
                "ON CONFLICT(unique_key) DO UPDATE SET "
                "  duration = MAX(COALESCE(nx_call_archive.duration, 0), COALESCE(excluded.duration, 0)),"
                "  db_name = COALESCE(NULLIF(nx_call_archive.db_name, ''), excluded.db_name),"
                "  location = COALESCE(NULLIF(nx_call_archive.location, ''), excluded.location),"
                "  sim_uuid = COALESCE(NULLIF(excluded.sim_uuid, ''), nx_call_archive.sim_uuid),"
                "  sim_label = COALESCE(NULLIF(excluded.sim_label, ''), nx_call_archive.sim_label),"
                "  sim_short_label = COALESCE(NULLIF(excluded.sim_short_label, ''), nx_call_archive.sim_short_label);";

            sqlite3_stmt *stmt = NULL;
            if (sqlite3_prepare_v2(db, upsertSQL, -1, &stmt, NULL) == SQLITE_OK) {
                for (NXCallRecord *rec in batch) {
                    double zdate = rec.date ? rec.date.timeIntervalSinceReferenceDate : 0.0;
                    NSString *uKey = [rec archiveUniqueKey];
                    sqlite3_bind_text(stmt, 1, uKey.UTF8String, -1, SQLITE_TRANSIENT);
                    sqlite3_bind_int64(stmt, 2, rec.pk);
                    [NXCallHistoryEngine bindOptionalText:rec.uniqueId stmt:stmt index:3];
                    sqlite3_bind_double(stmt, 4, zdate);
                    sqlite3_bind_double(stmt, 5, rec.duration);
                    [NXCallHistoryEngine bindOptionalText:rec.address stmt:stmt index:6];
                    [NXCallHistoryEngine bindOptionalText:(rec.rawDBName ?: rec.displayName) stmt:stmt index:7];
                    sqlite3_bind_int(stmt, 8, (int)rec.direction);
                    sqlite3_bind_int(stmt, 9, rec.isVideo ? 1 : 0);
                    [NXCallHistoryEngine bindOptionalText:rec.location stmt:stmt index:10];
                    [NXCallHistoryEngine bindOptionalText:rec.serviceProvider stmt:stmt index:11];
                    [NXCallHistoryEngine bindOptionalText:rec.simUUID stmt:stmt index:12];
                    [NXCallHistoryEngine bindOptionalText:rec.simLabel stmt:stmt index:13];
                    [NXCallHistoryEngine bindOptionalText:rec.simShortLabel stmt:stmt index:14];
                    if (sqlite3_step(stmt) == SQLITE_DONE) {
                        affected += (NSUInteger)sqlite3_changes(db);
                    }
                    sqlite3_reset(stmt);
                    sqlite3_clear_bindings(stmt);
                }
                sqlite3_finalize(stmt);
                sqlite3_exec(db, "COMMIT;", NULL, NULL, NULL);
            } else {
                errMsg = [NSString stringWithUTF8String:sqlite3_errmsg(db)];
                sqlite3_exec(db, "ROLLBACK;", NULL, NULL, NULL);
            }
        } else {
            errMsg = [NSString stringWithUTF8String:sqlite3_errmsg(db)];
        }
        sqlite3_close(db);

        if (affected > 0) {
            self->_lastDBMtime = -1;
            self->_lastWALMtime = -1;
            [self loadSynchronouslyIfNeededForce:YES];
            NXPostCallHistoryDarwinChanged();
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            if (affected > 0) {
                [[NSNotificationCenter defaultCenter] postNotificationName:NXCallHistoryDidChangeNotification object:self];
            }
            if (completion) {
                completion(affected, errMsg);
            }
        });
    });
}

@end
