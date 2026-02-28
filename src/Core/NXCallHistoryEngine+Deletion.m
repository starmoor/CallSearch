#import "NXCallHistoryEngine_Private.h"
#import <dlfcn.h>
#import <objc/message.h>

@implementation NXCallHistoryEngine (Deletion)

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
        *outError = NXLoc(@"CHManager 不可用", @"CHManager unavailable");
        return 0;
    }

    id mgr = [[mgrCls alloc] init];
    if (!mgr) {
        *outError = NXLoc(@"CHManager 初始化失败", @"Failed to initialize CHManager");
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
        *outError = ex.reason ?: NXLoc(@"读取系统通话记录失败", @"Failed to read system call history");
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
            *outError = NXLoc(@"CHManager 不支持删除接口", @"CHManager delete API unavailable");
            return 0;
        }
    } @catch (NSException *ex) {
        *outError = ex.reason ?: NXLoc(@"删除系统通话记录异常", @"Error deleting system call history");
        return 0;
    }

    return toDelete.count;
}

- (NSUInteger)deleteArchiveRecordsMatchingDigitsKey:(nullable NSString *)targetDigitsKey
                                       lowerAddress:(nullable NSString *)targetLowerAddress
                                          uniqueIds:(NSSet<NSString *> *)uniqueIds {
    sqlite3 *db = [self openArchiveDatabase];
    if (!db) return 0;

    NSUInteger deleted = 0;

    // Fast indexed path when deleting strictly by unique_key / unique_id
    if (targetDigitsKey.length == 0 && targetLowerAddress.length == 0) {
        if (uniqueIds.count > 0 && sqlite3_exec(db, "BEGIN IMMEDIATE;", NULL, NULL, NULL) == SQLITE_OK) {
            sqlite3_stmt *delStmt = NULL;
            if (sqlite3_prepare_v2(db, "DELETE FROM nx_call_archive WHERE unique_key = ?1 OR unique_id = ?1;", -1, &delStmt, NULL) == SQLITE_OK) {
                for (NSString *key in uniqueIds) {
                    if (key.length == 0) continue;
                    sqlite3_bind_text(delStmt, 1, key.UTF8String, -1, SQLITE_TRANSIENT);
                    if (sqlite3_step(delStmt) == SQLITE_DONE) {
                        deleted += (NSUInteger)sqlite3_changes(db);
                    }
                    sqlite3_reset(delStmt);
                    sqlite3_clear_bindings(delStmt);
                }
                sqlite3_finalize(delStmt);
                sqlite3_exec(db, "COMMIT;", NULL, NULL, NULL);
            } else {
                sqlite3_exec(db, "ROLLBACK;", NULL, NULL, NULL);
            }
        }
        sqlite3_close(db);
        return deleted;
    }

    NSMutableArray<NSString *> *keysToDelete = [NSMutableArray array];
    sqlite3_stmt *qStmt = NULL;
    if (sqlite3_prepare_v2(db, "SELECT unique_key, unique_id, address FROM nx_call_archive;", -1, &qStmt, NULL) == SQLITE_OK) {
        while (sqlite3_step(qStmt) == SQLITE_ROW) {
            NSString *uKey = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:0];
            NSString *uId = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:1];
            NSString *addr = [NXCallHistoryEngine stringFromSQLiteStatement:qStmt column:2];
            if (uKey.length == 0) continue;

            BOOL matched = [uniqueIds containsObject:uKey] ||
                           (uId.length > 0 && [uniqueIds containsObject:uId]) ||
                           [NXCallHistoryEngine address:addr matchesDigitsKey:targetDigitsKey lowerAddress:targetLowerAddress];
            if (matched) {
                [keysToDelete addObject:uKey];
            }
        }
        sqlite3_finalize(qStmt);
    }

    if (keysToDelete.count > 0 && sqlite3_exec(db, "BEGIN IMMEDIATE;", NULL, NULL, NULL) == SQLITE_OK) {
        sqlite3_stmt *delStmt = NULL;
        if (sqlite3_prepare_v2(db, "DELETE FROM nx_call_archive WHERE unique_key = ?1;", -1, &delStmt, NULL) == SQLITE_OK) {
            for (NSString *key in keysToDelete) {
                sqlite3_bind_text(delStmt, 1, key.UTF8String, -1, SQLITE_TRANSIENT);
                if (sqlite3_step(delStmt) == SQLITE_DONE) {
                    deleted += (NSUInteger)sqlite3_changes(db);
                }
                sqlite3_reset(delStmt);
                sqlite3_clear_bindings(delStmt);
            }
            sqlite3_finalize(delStmt);
            sqlite3_exec(db, "COMMIT;", NULL, NULL, NULL);
        } else {
            sqlite3_exec(db, "ROLLBACK;", NULL, NULL, NULL);
        }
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
                    completion(0, NXLoc(@"无效的电话号码", @"Invalid phone number"));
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
                [matchedUniqueIds addObject:[rec archiveUniqueKey]];
                memoryRemoved += 1;
            } else {
                [remaining addObject:rec];
            }
        }

        [self recordDeletedTombstones:matchedUniqueIds];

        NSString *sysErr = nil;
        NSUInteger sysDeleted = [self deleteSystemCallsMatchingDigitsKey:targetDigitsKey
                                                            lowerAddress:targetLowerAddress
                                                               uniqueIds:matchedUniqueIds
                                                                   error:&sysErr];
        NSUInteger archiveDeleted = [self deleteArchiveRecordsMatchingDigitsKey:targetDigitsKey
                                                                   lowerAddress:targetLowerAddress
                                                                      uniqueIds:matchedUniqueIds];

        [self setCachedRecordsSnapshot:remaining];
        self.totalCount = remaining.count;
        if (self.systemCount >= sysDeleted) {
            self.systemCount -= sysDeleted;
        } else {
            self.systemCount = 0;
        }
        self->_lastDBMtime = [NXCallHistoryEngine mtimeForPath:kNXCallHistoryDBPath];
        self->_lastWALMtime = [NXCallHistoryEngine mtimeForPath:kNXCallHistoryWALPath];

        NSUInteger finalDeleted = MAX(memoryRemoved, MAX(sysDeleted, archiveDeleted));
        if (finalDeleted > 0) {
            NXPostCallHistoryDarwinChanged();
        }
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

- (void)deleteArchiveRecordsWithUniqueIds:(NSSet<NSString *> *)uniqueIds
                               completion:(nullable void (^)(NSUInteger deletedCount))completion {
    if (uniqueIds.count == 0) {
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(0);
            });
        }
        return;
    }

    NSSet<NSString *> *idSet = [uniqueIds copy];
    dispatch_async(_engineQueue, ^{
        [self recordDeletedTombstones:idSet];
        NSUInteger archiveDeleted = [self deleteArchiveRecordsMatchingDigitsKey:nil
                                                                   lowerAddress:nil
                                                                      uniqueIds:idSet];

        NSUInteger memoryRemoved = 0;
        if (self->_records.count > 0) {
            NSMutableArray<NXCallRecord *> *remaining = [NSMutableArray arrayWithCapacity:self->_records.count];
            for (NXCallRecord *rec in self->_records) {
                if (rec.uniqueId.length > 0 && [idSet containsObject:rec.uniqueId]) {
                    memoryRemoved += 1;
                } else {
                    [remaining addObject:rec];
                }
            }
            [self setCachedRecordsSnapshot:remaining];
            self.totalCount = remaining.count;
        }
        self->_lastDBMtime = [NXCallHistoryEngine mtimeForPath:kNXCallHistoryDBPath];
        self->_lastWALMtime = [NXCallHistoryEngine mtimeForPath:kNXCallHistoryWALPath];

        NSUInteger finalDeleted = MAX(memoryRemoved, archiveDeleted);
        if (finalDeleted > 0) {
            NXPostCallHistoryDarwinChanged();
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (finalDeleted > 0) {
                [[NSNotificationCenter defaultCenter] postNotificationName:NXCallHistoryDidChangeNotification object:self];
            }
            if (completion) {
                completion(finalDeleted);
            }
        });
    });
}

- (void)deleteRecords:(NSArray<NXCallRecord *> *)records
           completion:(nullable void (^)(NSUInteger deletedCount, NSString * _Nullable errorMessage))completion {
    if (records.count == 0) {
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(0, nil);
            });
        }
        return;
    }

    NSMutableSet<NSString *> *uniqueKeys = [NSMutableSet setWithCapacity:records.count];
    for (NXCallRecord *rec in records) {
        NSString *key = [rec archiveUniqueKey];
        if (key.length > 0) {
            [uniqueKeys addObject:key];
        }
        if (rec.uniqueId.length > 0) {
            [uniqueKeys addObject:rec.uniqueId];
        }
    }

    if (uniqueKeys.count == 0) {
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(0, nil);
            });
        }
        return;
    }

    NSSet<NSString *> *idSet = [uniqueKeys copy];
    dispatch_async(_engineQueue, ^{
        [self recordDeletedTombstones:idSet];
        [self loadSynchronouslyIfNeededForce:NO];

        NSString *sysErr = nil;
        NSUInteger sysDeleted = [self deleteSystemCallsMatchingDigitsKey:nil
                                                            lowerAddress:nil
                                                               uniqueIds:idSet
                                                                   error:&sysErr];
        NSUInteger archiveDeleted = [self deleteArchiveRecordsMatchingDigitsKey:nil
                                                                   lowerAddress:nil
                                                                      uniqueIds:idSet];

        NSMutableArray<NXCallRecord *> *remaining = [NSMutableArray arrayWithCapacity:self->_records.count];
        NSUInteger memoryRemoved = 0;
        for (NXCallRecord *rec in self->_records) {
            if ((rec.uniqueId.length > 0 && [idSet containsObject:rec.uniqueId]) ||
                [idSet containsObject:[rec archiveUniqueKey]]) {
                memoryRemoved += 1;
            } else {
                [remaining addObject:rec];
            }
        }
        [self setCachedRecordsSnapshot:remaining];
        self.totalCount = remaining.count;
        if (self.systemCount >= sysDeleted) {
            self.systemCount -= sysDeleted;
        } else {
            self.systemCount = 0;
        }
        self->_lastDBMtime = [NXCallHistoryEngine mtimeForPath:kNXCallHistoryDBPath];
        self->_lastWALMtime = [NXCallHistoryEngine mtimeForPath:kNXCallHistoryWALPath];

        NSUInteger finalDeleted = MAX(memoryRemoved, MAX(sysDeleted, archiveDeleted));
        if (finalDeleted > 0) {
            NXPostCallHistoryDarwinChanged();
        }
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
