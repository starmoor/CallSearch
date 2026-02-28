#import <Foundation/Foundation.h>
#import "NXCallCoreUtils.h"
#import "NXCallRecord.h"
#import "NXCallHistoryEngine.h"
#import "NXCallHistoryEngine_Private.h"
#include <notify.h>
#include <pwd.h>
#include <stdio.h>
#include <unistd.h>

static void NXPrintUsage(void) {
    fprintf(stderr,
            "callsearch-cli - CallSearch shared-core CLI (read/write, AI & script friendly)\n\n"
            "Usage:\n"
            "  callsearch-cli recent  [--limit N] [--json] [--mask]\n"
            "  callsearch-cli search  [--query TEXT] [--scope all|missed|outgoing|incoming]\n"
            "                         [--sim LABEL_OR_UUID] [--days N] [--from YYYY-MM-DD] [--to YYYY-MM-DD]\n"
            "                         [--limit N] [--json] [--mask]\n"
            "  callsearch-cli stats   --number PHONE_OR_ADDRESS [--json] [--mask]\n"
            "  callsearch-cli sims    [--json]\n"
            "  callsearch-cli export  [--format json|csv] [--output PATH] [--query TEXT] [--days N] [--mask]\n"
            "  callsearch-cli doctor  [--runtime] [--json]\n"
            "  callsearch-cli sync    [--json]\n"
            "  callsearch-cli delete  (--id UNIQUE_ID [--id ...] | --number PHONE) [--dry-run] [--yes] [--json]\n"
            "  callsearch-cli import  --input JSON_PATH [--dry-run] [--yes] [--json]\n");
}

static BOOL NXDropPrivilegesToMobileIfRoot(void) {
    if (geteuid() != 0) {
        return YES;
    }
    struct passwd *pw = getpwnam("mobile");
    if (!pw) {
        return NO;
    }
    if (setgid(pw->pw_gid) != 0) {
        return NO;
    }
    if (setuid(pw->pw_uid) != 0) {
        return NO;
    }
    setenv("HOME", pw->pw_dir ?: "/var/mobile", 1);
    return YES;
}

static NSString *NXDirectionString(NXCallDirection dir) {
    switch (dir) {
        case NXCallDirectionOutgoing: return @"outgoing";
        case NXCallDirectionMissed:   return @"missed";
        case NXCallDirectionIncoming: return @"incoming";
    }
}

static NXCallDirection NXDirectionFromString(NSString * _Nullable str) {
    NSString *lower = str.lowercaseString;
    if ([lower isEqualToString:@"outgoing"]) return NXCallDirectionOutgoing;
    if ([lower isEqualToString:@"missed"]) return NXCallDirectionMissed;
    return NXCallDirectionIncoming;
}

static NXCallSearchScope NXScopeFromString(NSString * _Nullable str) {
    NSString *lower = str.lowercaseString;
    if ([lower isEqualToString:@"missed"]) return NXCallSearchScopeMissed;
    if ([lower isEqualToString:@"outgoing"]) return NXCallSearchScopeOutgoing;
    if ([lower isEqualToString:@"incoming"]) return NXCallSearchScopeIncoming;
    return NXCallSearchScopeAll;
}

static NSDate * _Nullable NXParseISODate(NSString * _Nullable str) {
    if (str.length == 0) return nil;
    static NSDateFormatter *fmt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        fmt = [[NSDateFormatter alloc] init];
        fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        fmt.dateFormat = @"yyyy-MM-dd";
    });
    return [fmt dateFromString:str];
}

static NSString *NXFormatISO8601(NSDate * _Nullable date) {
    if (!date) return @"";
    static NSISO8601DateFormatter *fmt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        fmt = [[NSISO8601DateFormatter alloc] init];
        fmt.formatOptions = NSISO8601DateFormatWithInternetDateTime;
    });
    return [fmt stringFromDate:date] ?: @"";
}

static NSDictionary<NSString *, id> *NXRecordToJSONDict(NXCallRecord *rec, BOOL mask) {
    NSString *addr = rec.address ?: @"";
    NSString *display = rec.displayName ?: @"";
    if (mask) {
        NSString *maskedAddr = NXMaskPhoneNumber(addr);
        if ([display isEqualToString:addr]) {
            display = maskedAddr;
        }
        addr = maskedAddr;
    }
    return @{
        @"uniqueKey": [rec archiveUniqueKey] ?: @"",
        @"uniqueId": rec.uniqueId ?: @"",
        @"timestamp": @(rec.date ? (long long)llround(rec.date.timeIntervalSince1970) : 0),
        @"isoDate": NXFormatISO8601(rec.date),
        @"duration": @(rec.duration),
        @"address": addr,
        @"displayName": display,
        @"direction": NXDirectionString(rec.direction),
        @"isVideo": @(rec.isVideo),
        @"location": rec.location ?: @"",
        @"serviceProvider": rec.serviceProvider ?: @"",
        @"simUUID": rec.simUUID ?: @"",
        @"simLabel": rec.simLabel ?: @"",
        @"simShortLabel": rec.simShortLabel ?: @"",
    };
}

static void NXWriteJSONObject(id obj, BOOL pretty) {
    NSJSONWritingOptions opts = NSJSONWritingSortedKeys;
    if (pretty) {
        opts |= NSJSONWritingPrettyPrinted;
    }
    NSError *err = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:obj options:opts error:&err];
    if (!data || err) {
        fprintf(stderr, "JSON serialization error: %s\n", (err.localizedDescription ?: @"unknown").UTF8String);
        return;
    }
    fwrite(data.bytes, 1, data.length, stdout);
    fputc('\n', stdout);
}

static NSString *NXCSVEscape(NSString * _Nullable s) {
    if (!s) return @"";
    if ([s containsString:@","] || [s containsString:@"\""] || [s containsString:@"\n"] || [s containsString:@"\r"]) {
        NSString *escaped = [s stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""];
        return [NSString stringWithFormat:@"\"%@\"", escaped];
    }
    return s;
}

static NSString * _Nullable NXResolveSIMFilterUUID(NXCallHistoryEngine *engine, NSString * _Nullable simArg) {
    if (simArg.length == 0) return nil;
    NSString *upper = simArg.uppercaseString;
    for (NXSIMIdentity *sim in engine.availableSIMs) {
        if ([sim.uuid.uppercaseString isEqualToString:upper] ||
            [sim.uuid.uppercaseString hasPrefix:upper] ||
            [sim.label.lowercaseString isEqualToString:simArg.lowercaseString] ||
            [sim.shortLabel.lowercaseString isEqualToString:simArg.lowercaseString]) {
            return sim.uuid;
        }
    }
    return upper;
}

static void NXPrintRecordsHuman(NSArray<NXCallRecord *> *records, BOOL mask) {
    for (NXCallRecord *rec in records) {
        NSString *addr = mask ? NXMaskPhoneNumber(rec.address) : (rec.address ?: @"");
        NSString *name = rec.displayName ?: @"";
        if (mask && [name isEqualToString:rec.address]) {
            name = addr;
        }
        NSString *simTag = rec.simShortLabel.length > 0 ? [NSString stringWithFormat:@"[%@] ", rec.simShortLabel] : @"";
        NSString *dateStr = NXFormatRelativeCallDate(rec.date, NO);
        printf("%s | %s%-8s | %s | %s | %s | id=%s\n",
               dateStr.UTF8String,
               simTag.UTF8String,
               NXDirectionString(rec.direction).UTF8String,
               name.UTF8String,
               addr.UTF8String,
               [rec formattedDuration].UTF8String,
               [rec archiveUniqueKey].UTF8String);
    }
}

static NSArray<NXCallRecord *> *NXRunSyncSearch(NXCallHistoryEngine *engine,
                                                NSString * _Nullable query,
                                                NXCallSearchScope scope,
                                                NSDate * _Nullable startDate,
                                                NSDate * _Nullable endDate,
                                                NSString * _Nullable simUUID,
                                                NSUInteger *outTotal) {
    __block NSArray<NXCallRecord *> *outResults = @[];
    __block NSUInteger total = 0;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [engine searchWithQuery:query
                      scope:scope
                  startDate:startDate
                    endDate:endDate
                    simUUID:simUUID
                 completion:^(NSArray<NXCallRecord *> *results, NSUInteger totalCount, __unused NSString *statusText) {
        outResults = results ?: @[];
        total = totalCount;
        dispatch_semaphore_signal(sem);
    }];
    // Pump main runloop briefly since engine dispatches completions onto main queue
    while (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_MSEC)) != 0) {
        [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    if (outTotal) *outTotal = total;
    return outResults;
}

static NSArray<NSString *> *NXFindRuntimeDiagSnapshotPaths(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    for (NSString *p in @[@"/tmp/nxcallsearch_diag.json", @"/private/tmp/nxcallsearch_diag.json"]) {
        if ([fm fileExistsAtPath:p]) {
            [paths addObject:p];
        }
    }
    NSString *containersRoot = @"/private/var/mobile/Containers/Data/Application";
    NSArray<NSString *> *apps = [fm contentsOfDirectoryAtPath:containersRoot error:nil];
    for (NSString *appDir in apps) {
        NSString *candidate = [[containersRoot stringByAppendingPathComponent:appDir]
                               stringByAppendingPathComponent:@"tmp/nxcallsearch_diag.json"];
        if ([fm fileExistsAtPath:candidate]) {
            [paths addObject:candidate];
        }
    }
    return paths;
}

static NSDictionary * _Nullable NXCollectRuntimeDiagSnapshot(NSString * _Nullable * _Nullable outPath) {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *stale in NXFindRuntimeDiagSnapshotPaths()) {
        [fm removeItemAtPath:stale error:nil];
    }

    notify_post("com.starmoor.callsearch.diag");

    NSString *foundPath = nil;
    for (int i = 0; i < 16; i++) {
        usleep(50000);
        NSArray<NSString *> *paths = NXFindRuntimeDiagSnapshotPaths();
        if (paths.count > 0) {
            foundPath = paths.firstObject;
            break;
        }
    }
    if (!foundPath) {
        if (outPath) *outPath = nil;
        return nil;
    }
    if (outPath) *outPath = foundPath;
    NSData *data = [NSData dataWithContentsOfFile:foundPath];
    if (!data) return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [obj isKindOfClass:[NSDictionary class]] ? obj : nil;
}

static void NXWaitMainSemaphore(dispatch_semaphore_t sem) {
    while (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_MSEC)) != 0) {
        [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        if (argc < 2) {
            NXPrintUsage();
            return 1;
        }

        NSString *cmd = [NSString stringWithUTF8String:argv[1]];
        if ([cmd isEqualToString:@"-h"] || [cmd isEqualToString:@"--help"] || [cmd isEqualToString:@"help"]) {
            NXPrintUsage();
            return 0;
        }

        if (!NXDropPrivilegesToMobileIfRoot()) {
            fprintf(stderr, "Warning: failed to drop root privileges to mobile; aborting to protect SQLite ownership.\n");
            return 2;
        }

        BOOL jsonOut = NO;
        BOOL mask = NO;
        BOOL dryRun = NO;
        BOOL yesFlag = NO;
        BOOL runtimeFlag = NO;
        NSString *query = nil;
        NSString *scopeStr = @"all";
        NSString *simArg = nil;
        NSString *fromStr = nil;
        NSString *toStr = nil;
        NSString *numberArg = nil;
        NSString *formatArg = @"json";
        NSString *outputPath = nil;
        NSString *inputPath = nil;
        NSInteger daysArg = 0;
        NSInteger limitArg = 0;
        NSMutableArray<NSString *> *idArgs = [NSMutableArray array];

        for (int i = 2; i < argc; i++) {
            NSString *arg = [NSString stringWithUTF8String:argv[i]];
            if ([arg isEqualToString:@"--json"]) {
                jsonOut = YES;
            } else if ([arg isEqualToString:@"--mask"]) {
                mask = YES;
            } else if ([arg isEqualToString:@"--dry-run"]) {
                dryRun = YES;
            } else if ([arg isEqualToString:@"--yes"] || [arg isEqualToString:@"-y"]) {
                yesFlag = YES;
            } else if ([arg isEqualToString:@"--runtime"]) {
                runtimeFlag = YES;
            } else if ([arg isEqualToString:@"--query"] && i + 1 < argc) {
                query = [NSString stringWithUTF8String:argv[++i]];
            } else if ([arg isEqualToString:@"--scope"] && i + 1 < argc) {
                scopeStr = [NSString stringWithUTF8String:argv[++i]];
            } else if ([arg isEqualToString:@"--sim"] && i + 1 < argc) {
                simArg = [NSString stringWithUTF8String:argv[++i]];
            } else if ([arg isEqualToString:@"--days"] && i + 1 < argc) {
                daysArg = atoi(argv[++i]);
            } else if ([arg isEqualToString:@"--from"] && i + 1 < argc) {
                fromStr = [NSString stringWithUTF8String:argv[++i]];
            } else if ([arg isEqualToString:@"--to"] && i + 1 < argc) {
                toStr = [NSString stringWithUTF8String:argv[++i]];
            } else if ([arg isEqualToString:@"--limit"] && i + 1 < argc) {
                limitArg = atoi(argv[++i]);
            } else if ([arg isEqualToString:@"--number"] && i + 1 < argc) {
                numberArg = [NSString stringWithUTF8String:argv[++i]];
            } else if ([arg isEqualToString:@"--id"] && i + 1 < argc) {
                [idArgs addObject:[NSString stringWithUTF8String:argv[++i]]];
            } else if ([arg isEqualToString:@"--format"] && i + 1 < argc) {
                formatArg = [NSString stringWithUTF8String:argv[++i]].lowercaseString;
            } else if ([arg isEqualToString:@"--output"] && i + 1 < argc) {
                outputPath = [NSString stringWithUTF8String:argv[++i]];
            } else if ([arg isEqualToString:@"--input"] && i + 1 < argc) {
                inputPath = [NSString stringWithUTF8String:argv[++i]];
            } else {
                fprintf(stderr, "Unknown or incomplete argument: %s\n", arg.UTF8String);
                return 1;
            }
        }

        NXCallHistoryEngine *engine = [NXCallHistoryEngine sharedEngine];
        dispatch_semaphore_t loadSem = dispatch_semaphore_create(0);
        [engine forceReloadWithCompletion:^(__unused NSUInteger count, __unused NSString * _Nullable err) {
            dispatch_semaphore_signal(loadSem);
        }];
        NXWaitMainSemaphore(loadSem);

        NSDate *startDate = nil;
        NSDate *endDate = nil;
        NSCalendar *cal = [NSCalendar currentCalendar];
        if (daysArg > 0) {
            NSDate *todayStart = [cal startOfDayForDate:[NSDate date]];
            startDate = [cal dateByAddingUnit:NSCalendarUnitDay value:-(daysArg - 1) toDate:todayStart options:0];
        }
        if (fromStr.length > 0) {
            startDate = NXParseISODate(fromStr);
        }
        if (toStr.length > 0) {
            NSDate *parsedTo = NXParseISODate(toStr);
            if (parsedTo) {
                endDate = [cal dateByAddingUnit:NSCalendarUnitDay value:1 toDate:parsedTo options:0];
            }
        }

        if ([cmd isEqualToString:@"recent"] || [cmd isEqualToString:@"search"]) {
            if ([cmd isEqualToString:@"recent"] && limitArg <= 0) {
                limitArg = 20;
            }
            NSString *simUUID = NXResolveSIMFilterUUID(engine, simArg);
            NSUInteger total = 0;
            NSArray<NXCallRecord *> *results = NXRunSyncSearch(engine, query, NXScopeFromString(scopeStr), startDate, endDate, simUUID, &total);
            NSUInteger matchedCount = results.count;
            if (limitArg > 0 && (NSUInteger)limitArg < results.count) {
                results = [results subarrayWithRange:NSMakeRange(0, (NSUInteger)limitArg)];
            }
            if (jsonOut) {
                NSMutableArray *items = [NSMutableArray arrayWithCapacity:results.count];
                for (NXCallRecord *rec in results) {
                    [items addObject:NXRecordToJSONDict(rec, mask)];
                }
                NXWriteJSONObject(@{
                    @"command": cmd,
                    @"totalCount": @(total),
                    @"matchedCount": @(matchedCount),
                    @"returnedCount": @(items.count),
                    @"masked": @(mask),
                    @"records": items,
                }, YES);
            } else {
                NXPrintRecordsHuman(results, mask);
                printf("--- %lu shown / %lu matched / %lu total ---\n",
                       (unsigned long)results.count, (unsigned long)matchedCount, (unsigned long)total);
            }
            return 0;
        }

        if ([cmd isEqualToString:@"stats"]) {
            if (numberArg.length == 0) {
                fprintf(stderr, "stats requires --number <phone_or_address>\n");
                return 1;
            }
            NXCallRecord *seed = [[NXCallRecord alloc] init];
            seed.address = numberArg;
            seed.normalizedDigits = [NXCallRecord normalizeDigits:numberArg];
            __block NXCallPeerStats *peerStats = nil;
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            [engine fetchHistoryForRecord:seed scope:NXCallSearchScopeAll completion:^(__unused NSArray<NXCallRecord *> *records, NXCallPeerStats *stats) {
                peerStats = stats;
                dispatch_semaphore_signal(sem);
            }];
            NXWaitMainSemaphore(sem);

            NSDictionary *payload = @{
                @"number": mask ? NXMaskPhoneNumber(numberArg) : numberArg,
                @"totalCount": @(peerStats.totalCount),
                @"incomingCount": @(peerStats.incomingCount),
                @"outgoingCount": @(peerStats.outgoingCount),
                @"missedCount": @(peerStats.missedCount),
                @"totalDurationSeconds": @(peerStats.totalDuration),
                @"formattedTotalDuration": [peerStats formattedTotalDuration] ?: @"0s",
                @"firstCallDate": NXFormatISO8601(peerStats.firstCallDate),
                @"lastCallDate": NXFormatISO8601(peerStats.lastCallDate),
            };
            if (jsonOut) {
                NXWriteJSONObject(payload, YES);
            } else {
                printf("Number:   %s\nTotal:    %lu (in=%lu, out=%lu, missed=%lu)\nDuration: %s\nFirst:    %s\nLast:     %s\n",
                       ((NSString *)payload[@"number"]).UTF8String,
                       (unsigned long)peerStats.totalCount,
                       (unsigned long)peerStats.incomingCount,
                       (unsigned long)peerStats.outgoingCount,
                       (unsigned long)peerStats.missedCount,
                       [peerStats formattedTotalDuration].UTF8String,
                       NXFormatISO8601(peerStats.firstCallDate).UTF8String,
                       NXFormatISO8601(peerStats.lastCallDate).UTF8String);
            }
            return 0;
        }

        if ([cmd isEqualToString:@"sims"]) {
            NSMutableArray *list = [NSMutableArray array];
            for (NXSIMIdentity *sim in engine.availableSIMs) {
                [list addObject:@{
                    @"uuid": sim.uuid ?: @"",
                    @"label": sim.label ?: @"",
                    @"shortLabel": sim.shortLabel ?: @"",
                    @"phoneNumber": mask ? NXMaskPhoneNumber(sim.phoneNumber) : (sim.phoneNumber ?: @""),
                    @"isActive": @(sim.isActive),
                }];
            }
            if (jsonOut) {
                NXWriteJSONObject(@{
                    @"hasMultipleSIMs": @(engine.hasMultipleSIMs),
                    @"sims": list,
                }, YES);
            } else {
                for (NSDictionary *d in list) {
                    printf("[%s] %s (%s) active=%s uuid=%s\n",
                           ((NSString *)d[@"shortLabel"]).UTF8String,
                           ((NSString *)d[@"label"]).UTF8String,
                           ((NSString *)d[@"phoneNumber"]).UTF8String,
                           [d[@"isActive"] boolValue] ? "yes" : "no",
                           ((NSString *)d[@"uuid"]).UTF8String);
                }
            }
            return 0;
        }

        if ([cmd isEqualToString:@"doctor"] || [cmd isEqualToString:@"sync"]) {
            NSFileManager *fm = [NSFileManager defaultManager];
            NSMutableDictionary *payload = [@{
                @"command": cmd,
                @"effectiveUID": @(geteuid()),
                @"totalCount": @(engine.totalCount),
                @"systemCount": @(engine.systemCount),
                @"archiveEnabled": @(engine.archiveEnabled),
                @"hasMultipleSIMs": @(engine.hasMultipleSIMs),
                @"simCount": @(engine.availableSIMs.count),
                @"dataSource": engine.dataSourceDescription ?: @"",
                @"lastError": engine.lastErrorMessage ?: [NSNull null],
                @"systemDBPath": kNXCallHistoryDBPath,
                @"systemDBExists": @([fm fileExistsAtPath:kNXCallHistoryDBPath]),
                @"archiveDBPath": kNXArchivePrimaryPath,
                @"archiveDBExists": @([fm fileExistsAtPath:kNXArchivePrimaryPath]),
            } mutableCopy];
            if ([cmd isEqualToString:@"sync"]) {
                NXPostCallHistoryDarwinChanged();
            }
            NSString *runtimeSnapPath = nil;
            NSDictionary *runtimeSnap = nil;
            if (runtimeFlag && [cmd isEqualToString:@"doctor"]) {
                runtimeSnap = NXCollectRuntimeDiagSnapshot(&runtimeSnapPath);
                payload[@"runtimeSnapshotPath"] = runtimeSnapPath ?: [NSNull null];
                payload[@"runtimeSnapshot"] = runtimeSnap ?: [NSNull null];
            }
            if (jsonOut) {
                NXWriteJSONObject(payload, YES);
            } else {
                printf("DataSource: %s | Archive=%s | Total=%lu | System=%lu | SIMs=%lu | UID=%u\n",
                       (engine.dataSourceDescription ?: @"").UTF8String,
                       engine.archiveEnabled ? "ON" : "OFF",
                       (unsigned long)engine.totalCount,
                       (unsigned long)engine.systemCount,
                       (unsigned long)engine.availableSIMs.count,
                       (unsigned int)geteuid());
                if (engine.lastErrorMessage.length > 0) {
                    printf("LastError:  %s\n", engine.lastErrorMessage.UTF8String);
                }
                if (runtimeFlag && [cmd isEqualToString:@"doctor"]) {
                    if (runtimeSnap) {
                        printf("Runtime:    pid=%s | path=%s\n",
                               [runtimeSnap[@"pid"] description].UTF8String,
                               (runtimeSnapPath ?: @"").UTF8String);
                        NXWriteJSONObject(runtimeSnap, YES);
                    } else {
                        printf("Runtime:    (no snapshot: MobilePhone may not be running)\n");
                    }
                }
            }
            return 0;
        }

        if ([cmd isEqualToString:@"export"]) {
            NSString *simUUID = NXResolveSIMFilterUUID(engine, simArg);
            NSArray<NXCallRecord *> *results = NXRunSyncSearch(engine, query, NXScopeFromString(scopeStr), startDate, endDate, simUUID, NULL);
            NSData *outData = nil;
            if ([formatArg isEqualToString:@"csv"]) {
                NSMutableString *csv = [NSMutableString stringWithString:@"uniqueKey,uniqueId,isoDate,timestamp,duration,direction,isVideo,displayName,address,location,serviceProvider,simUUID,simLabel,simShortLabel\n"];
                for (NXCallRecord *rec in results) {
                    NSDictionary *d = NXRecordToJSONDict(rec, mask);
                    [csv appendFormat:@"%@,%@,%@,%@,%@,%@,%@,%@,%@,%@,%@,%@,%@,%@\n",
                     NXCSVEscape(d[@"uniqueKey"]),
                     NXCSVEscape(d[@"uniqueId"]),
                     NXCSVEscape(d[@"isoDate"]),
                     d[@"timestamp"],
                     d[@"duration"],
                     NXCSVEscape(d[@"direction"]),
                     [d[@"isVideo"] boolValue] ? @"1" : @"0",
                     NXCSVEscape(d[@"displayName"]),
                     NXCSVEscape(d[@"address"]),
                     NXCSVEscape(d[@"location"]),
                     NXCSVEscape(d[@"serviceProvider"]),
                     NXCSVEscape(d[@"simUUID"]),
                     NXCSVEscape(d[@"simLabel"]),
                     NXCSVEscape(d[@"simShortLabel"])];
                }
                outData = [csv dataUsingEncoding:NSUTF8StringEncoding];
            } else {
                NSMutableArray *items = [NSMutableArray arrayWithCapacity:results.count];
                for (NXCallRecord *rec in results) {
                    [items addObject:NXRecordToJSONDict(rec, mask)];
                }
                outData = [NSJSONSerialization dataWithJSONObject:items options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
            }

            if (outputPath.length > 0) {
                NSError *writeErr = nil;
                if (![outData writeToFile:outputPath options:NSDataWritingAtomic error:&writeErr]) {
                    fprintf(stderr, "Failed to write %s: %s\n", outputPath.UTF8String, (writeErr.localizedDescription ?: @"unknown").UTF8String);
                    return 2;
                }
                if (jsonOut) {
                    NXWriteJSONObject(@{@"exportedCount": @(results.count), @"format": formatArg, @"output": outputPath}, YES);
                } else {
                    printf("Exported %lu records (%s) -> %s\n", (unsigned long)results.count, formatArg.UTF8String, outputPath.UTF8String);
                }
            } else if (outData) {
                fwrite(outData.bytes, 1, outData.length, stdout);
                if (![formatArg isEqualToString:@"csv"]) fputc('\n', stdout);
            }
            return 0;
        }

        if ([cmd isEqualToString:@"delete"]) {
            if (idArgs.count == 0 && numberArg.length == 0) {
                fprintf(stderr, "delete requires --id <unique_id> or --number <phone>\n");
                return 1;
            }
            NSArray<NXCallRecord *> *all = engine.cachedRecords;
            NSMutableArray<NXCallRecord *> *matched = [NSMutableArray array];
            if (idArgs.count > 0) {
                NSSet<NSString *> *targetIds = [NSSet setWithArray:idArgs];
                for (NXCallRecord *rec in all) {
                    if ((rec.uniqueId.length > 0 && [targetIds containsObject:rec.uniqueId]) ||
                        [targetIds containsObject:[rec archiveUniqueKey]]) {
                        [matched addObject:rec];
                    }
                }
            } else {
                NSString *targetDigits = [NXCallRecord stripChinaPrefix:[NXCallRecord normalizeDigits:numberArg]];
                for (NXCallRecord *rec in all) {
                    if (targetDigits.length > 0) {
                        NSString *recKey = [NXCallRecord stripChinaPrefix:rec.normalizedDigits];
                        if ([recKey isEqualToString:targetDigits]) {
                            [matched addObject:rec];
                        }
                    } else if ([rec.address.lowercaseString isEqualToString:numberArg.lowercaseString]) {
                        [matched addObject:rec];
                    }
                }
            }

            BOOL execute = (yesFlag && !dryRun);
            if (!execute) {
                NSMutableArray *preview = [NSMutableArray arrayWithCapacity:matched.count];
                for (NXCallRecord *rec in matched) {
                    [preview addObject:NXRecordToJSONDict(rec, mask)];
                }
                if (jsonOut) {
                    NXWriteJSONObject(@{
                        @"command": @"delete",
                        @"dryRun": @YES,
                        @"matchedCount": @(matched.count),
                        @"note": @"Pass --yes (without --dry-run) to execute deletion.",
                        @"records": preview,
                    }, YES);
                } else {
                    printf("[DRY-RUN] %lu record(s) matched. Re-run with --yes to delete:\n", (unsigned long)matched.count);
                    NXPrintRecordsHuman(matched, mask);
                }
                return 0;
            }

            __block NSUInteger deletedCount = 0;
            __block NSString *delErr = nil;
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            if (idArgs.count > 0) {
                [engine deleteRecords:matched completion:^(NSUInteger count, NSString * _Nullable errorMessage) {
                    deletedCount = count;
                    delErr = errorMessage;
                    dispatch_semaphore_signal(sem);
                }];
            } else {
                [engine deleteAllRecordsForAddress:numberArg completion:^(NSUInteger count, NSString * _Nullable errorMessage) {
                    deletedCount = count;
                    delErr = errorMessage;
                    dispatch_semaphore_signal(sem);
                }];
            }
            NXWaitMainSemaphore(sem);

            if (jsonOut) {
                NXWriteJSONObject(@{
                    @"command": @"delete",
                    @"dryRun": @NO,
                    @"deletedCount": @(deletedCount),
                    @"error": delErr ?: [NSNull null],
                }, YES);
            } else {
                printf("Deleted %lu record(s)%s\n",
                       (unsigned long)deletedCount,
                       delErr.length > 0 ? [NSString stringWithFormat:@" (warning: %@)", delErr].UTF8String : "");
            }
            return delErr.length > 0 && deletedCount == 0 ? 2 : 0;
        }

        if ([cmd isEqualToString:@"import"]) {
            if (inputPath.length == 0) {
                fprintf(stderr, "import requires --input <json_file>\n");
                return 1;
            }
            NSData *raw = [NSData dataWithContentsOfFile:inputPath];
            if (!raw) {
                fprintf(stderr, "Failed to read %s\n", inputPath.UTF8String);
                return 2;
            }
            NSError *parseErr = nil;
            id parsed = [NSJSONSerialization JSONObjectWithData:raw options:0 error:&parseErr];
            NSArray *entries = nil;
            if ([parsed isKindOfClass:[NSArray class]]) {
                entries = (NSArray *)parsed;
            } else if ([parsed isKindOfClass:[NSDictionary class]] && [parsed[@"records"] isKindOfClass:[NSArray class]]) {
                entries = parsed[@"records"];
            }
            if (!entries) {
                fprintf(stderr, "Invalid JSON input (expected array or {\"records\": [...]})\n");
                return 1;
            }

            NSMutableArray<NXCallRecord *> *toImport = [NSMutableArray arrayWithCapacity:entries.count];
            for (id item in entries) {
                if (![item isKindOfClass:[NSDictionary class]]) continue;
                NSDictionary *d = (NSDictionary *)item;
                NXCallRecord *rec = [[NXCallRecord alloc] init];
                rec.uniqueId = [d[@"uniqueId"] isKindOfClass:[NSString class]] ? d[@"uniqueId"] : nil;
                rec.address = [d[@"address"] isKindOfClass:[NSString class]] ? d[@"address"] : nil;
                rec.normalizedDigits = [NXCallRecord normalizeDigits:rec.address];
                rec.rawDBName = [d[@"displayName"] isKindOfClass:[NSString class]] ? d[@"displayName"] : nil;
                rec.displayName = rec.rawDBName ?: rec.address ?: NXUnknownNumberTitle();
                if ([d[@"timestamp"] respondsToSelector:@selector(doubleValue)] && [d[@"timestamp"] doubleValue] > 0) {
                    rec.date = [NSDate dateWithTimeIntervalSince1970:[d[@"timestamp"] doubleValue]];
                }
                if ([d[@"duration"] respondsToSelector:@selector(doubleValue)]) {
                    rec.duration = [d[@"duration"] doubleValue];
                }
                rec.direction = NXDirectionFromString([d[@"direction"] isKindOfClass:[NSString class]] ? d[@"direction"] : nil);
                rec.isVideo = [d[@"isVideo"] respondsToSelector:@selector(boolValue)] ? [d[@"isVideo"] boolValue] : NO;
                rec.location = [d[@"location"] isKindOfClass:[NSString class]] ? d[@"location"] : nil;
                rec.serviceProvider = [d[@"serviceProvider"] isKindOfClass:[NSString class]] ? d[@"serviceProvider"] : nil;
                rec.simUUID = [d[@"simUUID"] isKindOfClass:[NSString class]] ? d[@"simUUID"] : nil;
                rec.simLabel = [d[@"simLabel"] isKindOfClass:[NSString class]] ? d[@"simLabel"] : nil;
                rec.simShortLabel = [d[@"simShortLabel"] isKindOfClass:[NSString class]] ? d[@"simShortLabel"] : nil;
                if (rec.address.length > 0 || rec.uniqueId.length > 0) {
                    [toImport addObject:rec];
                }
            }

            BOOL execute = (yesFlag && !dryRun);
            if (!execute) {
                if (jsonOut) {
                    NXWriteJSONObject(@{
                        @"command": @"import",
                        @"dryRun": @YES,
                        @"candidateCount": @(toImport.count),
                        @"note": @"Pass --yes (without --dry-run) to execute import.",
                    }, YES);
                } else {
                    printf("[DRY-RUN] %lu valid record(s) ready to import from %s. Re-run with --yes to import.\n",
                           (unsigned long)toImport.count, inputPath.UTF8String);
                }
                return 0;
            }

            __block NSUInteger importedCount = 0;
            __block NSString *impErr = nil;
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            [engine importRecordsIntoArchive:toImport completion:^(NSUInteger count, NSString * _Nullable errorMessage) {
                importedCount = count;
                impErr = errorMessage;
                dispatch_semaphore_signal(sem);
            }];
            NXWaitMainSemaphore(sem);

            if (jsonOut) {
                NXWriteJSONObject(@{
                    @"command": @"import",
                    @"dryRun": @NO,
                    @"candidateCount": @(toImport.count),
                    @"importedCount": @(importedCount),
                    @"error": impErr ?: [NSNull null],
                }, YES);
            } else {
                printf("Imported %lu / %lu record(s)\n", (unsigned long)importedCount, (unsigned long)toImport.count);
            }
            return impErr.length > 0 ? 2 : 0;
        }

        fprintf(stderr, "Unknown command: %s\n", cmd.UTF8String);
        NXPrintUsage();
        return 1;
    }
}
