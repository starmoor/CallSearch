#import <Foundation/Foundation.h>
#import "NXCallCoreUtils.h"
#import "NXCallRecord.h"
#import "NXCallHistoryEngine.h"
#import "NXCallHistoryEngine_Private.h"
#import "NXT9SearchEngine.h"
#include <stdio.h>
#include <stdlib.h>

// Expose private helpers for direct white-box unit testing
@interface NXCallHistoryEngine (TestAccess)
- (nullable NSArray<NXCallRecord *> *)filterTombstonedRecords:(nullable NSArray<NXCallRecord *> *)records;
- (void)preserveSearchIndexesFrom:(NSArray<NXCallRecord *> *)oldRecords into:(NSArray<NXCallRecord *> *)newRecords;
+ (BOOL)record:(NXCallRecord *)rec matchesTokens:(NSArray<NSString *> *)tokens digitTokens:(NSArray<NSString *> *)digitTokens;
@end

@interface NXT9SearchEngine (TestAccess)
+ (void)extractT9ForName:(nullable NSString *)name
                initials:(NSString * _Nullable * _Nonnull)outInitials
                    full:(NSString * _Nullable * _Nonnull)outFull
                 offsets:(NSArray<NSNumber *> * _Nullable * _Nonnull)outOffsets;
+ (NSDictionary<NSString *, NSString *> *)polyphonicSurnameMap;
+ (NSInteger)pinyinScoreForDigits:(NSString *)digits
                          initials:(nullable NSString *)initials
                              full:(nullable NSString *)full
                           offsets:(nullable NSArray<NSNumber *> *)offsets;
+ (NSRange)rangeInFormattedAddress:(NSString *)address
                 forNormalizedDigits:(NSString *)normalizedDigits
                         queryDigits:(NSString *)queryDigits;
@end

static int gPassed = 0;
static int gFailed = 0;

#define NX_ASSERT(cond, fmt, ...) do { \
    if (cond) { \
        gPassed++; \
    } else { \
        gFailed++; \
        fprintf(stderr, "  [FAIL] %s:%d: " fmt "\n", __FILE__, __LINE__, ##__VA_ARGS__); \
    } \
} while (0)

#define NX_ASSERT_STR_EQ(actual, expected, label) do { \
    NSString *_a = (actual); \
    NSString *_e = (expected); \
    BOOL _ok = (_a == _e) || (_a && _e && [_a isEqualToString:_e]); \
    NX_ASSERT(_ok, "%s: expected '%s', got '%s'", (label), (_e ?: @"<nil>").UTF8String, (_a ?: @"<nil>").UTF8String); \
} while (0)

static void waitSemaphoreWithMainLoop(dispatch_semaphore_t sem) {
    while (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_MSEC)) != 0) {
        [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    }
}

#pragma mark - 1. Phone, Masking & Date Tests

static void testPhoneAndDateUtils(void) {
    printf("[Suite] Phone, Masking & Date Utils\n");

    NX_ASSERT_STR_EQ([NXCallRecord normalizeDigits:@"+86 138-0013-8000"], @"8613800138000", "normalizeDigits");
    NX_ASSERT_STR_EQ([NXCallRecord stripChinaPrefix:@"8613800138000"], @"13800138000", "stripChinaPrefix 86");
    NX_ASSERT_STR_EQ([NXCallRecord stripChinaPrefix:@"008613800138000"], @"13800138000", "stripChinaPrefix 0086");
    NX_ASSERT_STR_EQ([NXCallRecord stripChinaPrefix:@"13800138000"], @"13800138000", "stripChinaPrefix plain");

    NX_ASSERT_STR_EQ([NXCallRecord formatPhoneNumber:@"13800138000"], @"138 0013 8000", "format CN mobile");
    NX_ASSERT_STR_EQ([NXCallRecord formatPhoneNumber:@"+8613800138000"], @"+86 138 0013 8000", "format +86 mobile");
    NX_ASSERT_STR_EQ([NXCallRecord formatPhoneNumber:@"4008208820"], @"400 820 8820", "format 400");
    NX_ASSERT_STR_EQ([NXCallRecord formatPhoneNumber:@"01088886666"], @"010 8888 6666", "format 010 landline");
    NX_ASSERT_STR_EQ([NXCallRecord formatPhoneNumber:@"user@example.com"], @"user@example.com", "format email untouched");

    NX_ASSERT_STR_EQ(NXMaskPhoneNumber(@"13800138000"), @"138****8000", "mask CN mobile");
    NX_ASSERT_STR_EQ(NXMaskPhoneNumber(@"+86 138 0013 8000"), @"+86 1** **** 8000", "mask formatted +86");
    NX_ASSERT_STR_EQ(NXMaskPhoneNumber(@"10086"), @"10086", "mask short number untouched");
    NX_ASSERT_STR_EQ(NXMaskPhoneNumber(@"alice@example.com"), @"al***@example.com", "mask email");

    // Relative date formatting (today, yesterday, previous year)
    NSDate *now = [NSDate date];
    NSString *todayStr = NXFormatRelativeCallDate(now, NO);
    NX_ASSERT([todayStr containsString:@":"], "today date contains HH:mm");

    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDate *yesterday = [cal dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:now options:0];
    NSString *yestStr = NXFormatRelativeCallDate(yesterday, NO);
    NX_ASSERT([yestStr hasPrefix:@"昨天"] || [yestStr hasPrefix:@"Yesterday"], "yesterday label detected");

    NSDate *twoYearsAgo = [cal dateByAddingUnit:NSCalendarUnitYear value:-2 toDate:now options:0];
    NSString *oldFull = NXFormatRelativeCallDate(twoYearsAgo, NO);
    NSString *oldCompact = NXFormatRelativeCallDate(twoYearsAgo, YES);
    NX_ASSERT(oldFull.length >= 16, "full year date formatted: %s", oldFull.UTF8String);
    NX_ASSERT(oldCompact.length >= 14 && oldCompact.length < oldFull.length, "compact date shorter than full");
}

#pragma mark - 2. Search Index & Reuse Tests

static void testSearchIndexAndReuse(void) {
    printf("[Suite] Search Index & Reuse\n");

    NXCallRecord *rec = [[NXCallRecord alloc] init];
    rec.uniqueId = @"UID-IDX-1";
    rec.displayName = @"张三丰";
    rec.address = @"+8613800138000";
    rec.normalizedDigits = [NXCallRecord normalizeDigits:rec.address];
    rec.location = @"上海";
    rec.simLabel = @"主号";
    rec.simShortLabel = @"主";
    rec.date = [NSDate dateWithTimeIntervalSince1970:1734825600]; // 2024-12-22 UTC
    [rec ensureSearchIndex];

    NX_ASSERT([rec.pinyinFull containsString:@"zhangsanfeng"], "pinyinFull contains zhangsanfeng");
    NX_ASSERT([rec.pinyinInitials containsString:@"zsf"], "pinyinInitials contains zsf");
    BOOL matchMulti = [NXCallHistoryEngine record:rec matchesTokens:@[@"zsf", @"1380013"] digitTokens:@[@"", @"1380013"]];
    BOOL matchSIM = [NXCallHistoryEngine record:rec matchesTokens:@[@"主号"] digitTokens:@[@""]];
    BOOL matchWrong = [NXCallHistoryEngine record:rec matchesTokens:@[@"李四"] digitTokens:@[@""]];
    NX_ASSERT(matchMulti, "multi-token pinyin + number match");
    NX_ASSERT(matchSIM, "matches SIM label");
    NX_ASSERT(!matchWrong, "rejects non-matching token");

    // Identical record should reuse built search index
    NXCallRecord *clone = [[NXCallRecord alloc] init];
    clone.uniqueId = @"UID-IDX-1";
    clone.displayName = @"张三丰";
    clone.address = @"+8613800138000";
    clone.normalizedDigits = rec.normalizedDigits;
    clone.location = @"上海";
    clone.simLabel = @"主号";
    clone.simShortLabel = @"主";
    clone.date = rec.date;
    NX_ASSERT([clone copySearchIndexIfUnchangedFromRecord:rec], "unchanged record reuses search index");
    NX_ASSERT_STR_EQ(clone.pinyinInitials, rec.pinyinInitials, "reused pinyinInitials matches");

    // Changed SIM label must invalidate reuse
    NXCallRecord *changed = [[NXCallRecord alloc] init];
    changed.uniqueId = @"UID-IDX-1";
    changed.displayName = @"张三丰";
    changed.address = @"+8613800138000";
    changed.normalizedDigits = rec.normalizedDigits;
    changed.location = @"上海";
    changed.simLabel = @"工作号";
    changed.simShortLabel = @"工";
    changed.date = rec.date;
    NX_ASSERT(![changed copySearchIndexIfUnchangedFromRecord:rec], "changed SIM label rejects index reuse");
}

#pragma mark - 3. Dual-SIM Preference & Resolution Tests

static void testDualSIMResolution(void) {
    printf("[Suite] Dual-SIM Preference & Resolution\n");

    NXCallHistoryEngine *engine = [NXCallHistoryEngine sharedEngine];
    NXSIMIdentity *primary = [[NXSIMIdentity alloc] init];
    primary.uuid = @"AAAA-1111";
    primary.label = @"主号";
    primary.shortLabel = @"主";
    primary.isActive = YES;

    NXSIMIdentity *secondary = [[NXSIMIdentity alloc] init];
    secondary.uuid = @"BBBB-2222";
    secondary.label = @"副号";
    secondary.shortLabel = @"副";
    secondary.isActive = YES;

    engine->_simIdentityMap = @{@"AAAA-1111": primary, @"BBBB-2222": secondary};
    engine->_activeSIMList = @[primary, secondary];
    engine->_simIdentitiesLoaded = YES;

    // Zero UUID ignored, falls back to outgoing UUID
    NSString *picked1 = [engine preferredSIMUUIDFromLocalUUID:@"00000000-0000-0000-0000-000000000000" outgoingUUID:@"bbbb-2222"];
    NX_ASSERT_STR_EQ(picked1, @"BBBB-2222", "all-zero localUUID falls back to outgoingUUID");

    // Unmatched localUUID falls back to active outgoingUUID
    NSString *picked2 = [engine preferredSIMUUIDFromLocalUUID:@"DEAD-9999" outgoingUUID:@"aaaa-1111"];
    NX_ASSERT_STR_EQ(picked2, @"AAAA-1111", "unmatched localUUID falls back to active outgoingUUID");

    // Active localUUID wins over outgoingUUID
    NSString *picked3 = [engine preferredSIMUUIDFromLocalUUID:@"aaaa-1111" outgoingUUID:@"bbbb-2222"];
    NX_ASSERT_STR_EQ(picked3, @"AAAA-1111", "active localUUID wins");

    // Both inactive -> preserve localUUID for historical SIM tracking
    NSString *picked4 = [engine preferredSIMUUIDFromLocalUUID:@"OLD-1234" outgoingUUID:@"OLD-5678"];
    NX_ASSERT_STR_EQ(picked4, @"OLD-1234", "inactive localUUID preserved for historical tracking");
}

#pragma mark - 4. SQLite Archive, Import, SIM Rename & Tombstone Tests

static void testArchiveAndTombstones(void) {
    printf("[Suite] SQLite Archive, Import, SIM Rename & Tombstones\n");

    NXCallHistoryEngine *engine = [NXCallHistoryEngine sharedEngine];

    NXCallRecord *r1 = [[NXCallRecord alloc] init];
    r1.uniqueId = @"ARCH-001";
    r1.address = @"13900139000";
    r1.normalizedDigits = @"13900139000";
    r1.rawDBName = @"旧库名";
    r1.displayName = @"通讯录联系人名";
    r1.date = [NSDate dateWithTimeIntervalSince1970:1734800000];
    r1.duration = 45.0;
    r1.direction = NXCallDirectionIncoming;
    r1.location = @"北京";
    r1.simUUID = @"CCCC-3333";
    r1.simLabel = @"副号";
    r1.simShortLabel = @"副";

    NSArray<NXCallRecord *> *loaded1 = [engine syncAndLoadArchiveWithSystemRecords:@[r1]];
    NX_ASSERT(loaded1.count == 1, "archive stores initial record (got %lu)", (unsigned long)loaded1.count);
    NX_ASSERT_STR_EQ(loaded1.firstObject.rawDBName, @"旧库名", "db_name preserves rawDBName without contact pollution");
    NX_ASSERT_STR_EQ(loaded1.firstObject.simLabel, @"副号", "initial sim_label stored");

    // Rename SIM label and re-sync -> archive must update sim_label
    r1.simLabel = @"工作卡";
    r1.simShortLabel = @"工";
    NSArray<NXCallRecord *> *loaded2 = [engine syncAndLoadArchiveWithSystemRecords:@[r1]];
    NX_ASSERT(loaded2.count == 1, "archive still has 1 record after upsert");
    NX_ASSERT_STR_EQ(loaded2.firstObject.simLabel, @"工作卡", "renamed sim_label persisted to archive");
    NX_ASSERT_STR_EQ(loaded2.firstObject.simShortLabel, @"工", "renamed sim_short_label persisted to archive");

    // Batch import a second record
    NXCallRecord *r2 = [[NXCallRecord alloc] init];
    r2.uniqueId = @"ARCH-002";
    r2.address = @"13700137000";
    r2.normalizedDigits = @"13700137000";
    r2.rawDBName = @"测试导入";
    r2.displayName = @"测试导入";
    r2.date = [NSDate dateWithTimeIntervalSince1970:1734803600];
    r2.duration = 120.0;
    r2.direction = NXCallDirectionOutgoing;

    __block NSUInteger imported = 0;
    __block NSString *impErr = nil;
    dispatch_semaphore_t impSem = dispatch_semaphore_create(0);
    [engine importRecordsIntoArchive:@[r2] completion:^(NSUInteger count, NSString * _Nullable err) {
        imported = count;
        impErr = err;
        dispatch_semaphore_signal(impSem);
    }];
    waitSemaphoreWithMainLoop(impSem);
    NX_ASSERT(imported == 1 && impErr == nil, "importRecordsIntoArchive succeeded (count=%lu)", (unsigned long)imported);

    // Tombstone blocks resurrection of deleted record
    [engine recordDeletedTombstones:[NSSet setWithObject:@"ARCH-001"]];
    NSArray<NXCallRecord *> *filtered = [engine filterTombstonedRecords:@[r1, r2]];
    NX_ASSERT(filtered.count == 1 && [filtered.firstObject.uniqueId isEqualToString:@"ARCH-002"], "tombstone filters deleted record");

    // Delete ARCH-002 from archive and verify removal
    __block NSUInteger delCount = 0;
    dispatch_semaphore_t delSem = dispatch_semaphore_create(0);
    [engine deleteArchiveRecordsWithUniqueIds:[NSSet setWithObject:@"ARCH-002"] completion:^(NSUInteger count) {
        delCount = count;
        dispatch_semaphore_signal(delSem);
    }];
    waitSemaphoreWithMainLoop(delSem);
    NX_ASSERT(delCount >= 1, "deleteArchiveRecordsWithUniqueIds deleted ARCH-002");

    NSArray<NXCallRecord *> *afterDel = [engine syncAndLoadArchiveWithSystemRecords:nil];
    NX_ASSERT(afterDel.count == 1 && [afterDel.firstObject.uniqueId isEqualToString:@"ARCH-001"], "only ARCH-001 remains in archive");
}

#pragma mark - 5. T9 Polyphonic Surname & Number Range Tests

static void testT9PolyphonicAndHighlighting(void) {
    printf("[Suite] T9 Polyphonic Surnames & Number Range\n");

    NSDictionary<NSString *, NSString *> *polyMap = [NXT9SearchEngine polyphonicSurnameMap];
    NX_ASSERT_STR_EQ(polyMap[@"曾"], @"zeng", "polyphonic 曾 -> zeng");
    NX_ASSERT_STR_EQ(polyMap[@"单"], @"shan", "polyphonic 单 -> shan");
    NX_ASSERT_STR_EQ(polyMap[@"解"], @"xie", "polyphonic 解 -> xie");
    NX_ASSERT_STR_EQ(polyMap[@"仇"], @"qiu", "polyphonic 仇 -> qiu");
    NX_ASSERT_STR_EQ(polyMap[@"朴"], @"piao", "polyphonic 朴 -> piao");

    // Verify alt T9 generation for "曾明" -> zeng ming -> initials "96" (z=9, m=6)
    NSString *altInit = nil;
    NSString *altFull = nil;
    NSArray<NSNumber *> *altOffsets = nil;
    [NXT9SearchEngine extractT9ForName:@"zeng 明" initials:&altInit full:&altFull offsets:&altOffsets];
    NX_ASSERT_STR_EQ(altInit, @"96", "T9 initials for zeng ming is 96");
    NSInteger scoreExact = [NXT9SearchEngine pinyinScoreForDigits:@"96" initials:altInit full:altFull offsets:altOffsets];
    NX_ASSERT(scoreExact == 1200, "exact T9 initials score is 1200 (got %ld)", (long)scoreExact);

    // English T9: "John Smith" -> J(5)o(6)h(4)n(6) S(7)m(6)i(4)t(8)h(4)
    NSString *enInit = nil, *enFull = nil;
    NSArray<NSNumber *> *enOffsets = nil;
    [NXT9SearchEngine extractT9ForName:@"John Smith" initials:&enInit full:&enFull offsets:&enOffsets];
    NX_ASSERT_STR_EQ(enInit, @"57", "English T9 initials for John Smith is 57");
    NX_ASSERT_STR_EQ(enFull, @"564676484", "English T9 full for John Smith is 564676484");

    // Russian (Cyrillic) T9: "Иван Петров" -> И(4)в(2)а(2)н(5) П(5)е(3)т(6)р(6)о(5)в(2)
    NSString *ruInit = nil, *ruFull = nil;
    NSArray<NSNumber *> *ruOffsets = nil;
    [NXT9SearchEngine extractT9ForName:@"Иван Петров" initials:&ruInit full:&ruFull offsets:&ruOffsets];
    NX_ASSERT_STR_EQ(ruInit, @"45", "Russian T9 initials for Иван Петров is 45");
    NX_ASSERT_STR_EQ(ruFull, @"4225536652", "Russian T9 full for Иван Петров is 4225536652");

    // Number range mapping across formatted spaces
    NSRange r = [NXT9SearchEngine rangeInFormattedAddress:@"+86 138 0013 8000"
                                      forNormalizedDigits:@"8613800138000"
                                              queryDigits:@"1380013"];
    NX_ASSERT(r.location == 4 && r.length == 8, "formatted range spans space (loc=%lu len=%lu)", (unsigned long)r.location, (unsigned long)r.length);
}

int main(void) {
    @autoreleasepool {
        // Point archive DB to an isolated temp file
        NSString *tempDir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                             [NSString stringWithFormat:@"nxcallsearch-tests-%d", getpid()]];
        [[NSFileManager defaultManager] createDirectoryAtPath:tempDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *tempDB = [tempDir stringByAppendingPathComponent:@"test_archive.sqlite"];
        setenv("NX_CALLSEARCH_ARCHIVE_PATH", tempDB.UTF8String, 1);

        testPhoneAndDateUtils();
        testSearchIndexAndReuse();
        testDualSIMResolution();
        testArchiveAndTombstones();
        testT9PolyphonicAndHighlighting();

        [[NSFileManager defaultManager] removeItemAtPath:tempDir error:nil];

        printf("\n=== CallSearch Core Tests: %d passed, %d failed ===\n", gPassed, gFailed);
        return (gFailed == 0) ? 0 : 1;
    }
}
