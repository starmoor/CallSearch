#import "NXCallDiag.h"
#import "NXCallHistoryEngine.h"
#import "NXCallHistoryEngine_Private.h"
#import "NXT9SearchEngine.h"
#import <os/lock.h>
#import <os/log.h>
#include <notify.h>
#include <unistd.h>

static os_unfair_lock gHookLock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSString *, NSNumber *> *gHookGroups = nil;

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

void NXCallDiagRecordHookGroup(NSString *groupName, BOOL active) {
    if (groupName.length == 0) return;
    os_unfair_lock_lock(&gHookLock);
    if (!gHookGroups) {
        gHookGroups = [NSMutableDictionary dictionary];
    }
    gHookGroups[groupName] = @(active);
    os_unfair_lock_unlock(&gHookLock);
}

static NSDictionary<NSString *, NSNumber *> *NXCopyHookGroupsSnapshot(void) {
    os_unfair_lock_lock(&gHookLock);
    NSDictionary<NSString *, NSNumber *> *copy = [gHookGroups copy] ?: @{};
    os_unfair_lock_unlock(&gHookLock);
    return copy;
}

NSString * _Nullable NXCallDiagDumpSnapshotNow(void) {
    NXCallHistoryEngine *engine = [NXCallHistoryEngine sharedEngine];
    NSArray<NXSIMIdentity *> *sims = engine.availableSIMs ?: @[];
    NSMutableArray<NSDictionary *> *simList = [NSMutableArray arrayWithCapacity:sims.count];
    for (NXSIMIdentity *sim in sims) {
        NSString *shortUUID = sim.uuid.length > 8 ? [sim.uuid substringToIndex:8] : (sim.uuid ?: @"");
        [simList addObject:@{
            @"uuidPrefix": shortUUID,
            @"label": sim.label ?: @"",
            @"shortLabel": sim.shortLabel ?: @"",
            @"isActive": @(sim.isActive),
        }];
    }

    NSDictionary *t9Info = [[NXT9SearchEngine sharedEngine] diagnosticSnapshot];
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL sysDBExists = [fm fileExistsAtPath:kNXCallHistoryDBPath];
    BOOL archDBExists = [fm fileExistsAtPath:kNXArchivePrimaryPath];

    NSDictionary *payload = @{
        @"pid": @(getpid()),
        @"bundleId": [NSBundle mainBundle].bundleIdentifier ?: @"",
        @"timestamp": @((long long)[[NSDate date] timeIntervalSince1970]),
        @"hooks": NXCopyHookGroupsSnapshot(),
        @"historyEngine": @{
            @"totalCount": @(engine.totalCount),
            @"systemCount": @(engine.systemCount),
            @"cachedCount": @(engine.cachedRecords.count),
            @"archiveEnabled": @(engine.archiveEnabled),
            @"hasMultipleSIMs": @(engine.hasMultipleSIMs),
            @"isLoading": @(engine.isLoading),
            @"dataSource": engine.dataSourceDescription ?: @"",
            @"lastError": engine.lastErrorMessage ?: [NSNull null],
            @"availableSIMs": simList,
            @"systemDBExists": @(sysDBExists),
            @"archiveDBExists": @(archDBExists),
        },
        @"t9Engine": t9Info ?: @{},
    };

    NSError *jsonErr = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload
                                                   options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys
                                                     error:&jsonErr];
    if (!data || jsonErr) {
        NXCallLog(@"diag serialize failed: %@", jsonErr.localizedDescription ?: @"unknown");
        return nil;
    }

    NSString *primaryPath = @NX_DIAG_SNAPSHOT_PATH;
    if ([data writeToFile:primaryPath atomically:YES]) {
        NXCallLog(@"diag snapshot written -> %@ (total=%lu, archive=%d)",
                  primaryPath, (unsigned long)engine.totalCount, engine.archiveEnabled);
        return primaryPath;
    }

    NSString *fallbackPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"nxcallsearch_diag.json"];
    if ([data writeToFile:fallbackPath atomically:YES]) {
        NXCallLog(@"diag snapshot written (fallback) -> %@", fallbackPath);
        return fallbackPath;
    }

    NXCallLog(@"diag snapshot write failed for both %@ and %@", primaryPath, fallbackPath);
    return nil;
}

void NXCallDiagInstallIfNeeded(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        static int sDiagTok = 0;
        notify_register_dispatch(NX_DIAG_NOTE_REQ, &sDiagTok,
                                 dispatch_get_global_queue(QOS_CLASS_UTILITY, 0),
                                 ^(__unused int tok) {
            @autoreleasepool {
                NXCallDiagDumpSnapshotNow();
            }
        });
    });
}
