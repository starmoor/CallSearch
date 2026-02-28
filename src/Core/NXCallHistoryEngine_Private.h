#import "NXCallHistoryEngine.h"
#import "NXCallCoreUtils.h"
#import <os/lock.h>
#import <sqlite3.h>
#import <stdatomic.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString * const kNXCallHistoryDBPath;
FOUNDATION_EXPORT NSString * const kNXCallHistoryWALPath;
FOUNDATION_EXPORT NSString * const kNXArchivePrimaryPath;

@interface NXContactInfo : NSObject
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, copy, nullable) NSString *organization;
@property (nonatomic, copy, nullable) NSString *nickname;
@property (nonatomic, copy) NSString *identifier;
@end

@interface NXCallHistoryEngine () {
@public
    dispatch_queue_t _engineQueue;
    os_unfair_lock _recordsLock;
    NSArray<NXCallRecord *> *_records;
    NSDictionary<NSString *, NXContactInfo *> *_contactExactMap;
    NSDictionary<NSString *, NXContactInfo *> *_contactSuffix11Map;
    NSDictionary<NSString *, NXContactInfo *> *_contactSuffix8Map;
    BOOL _contactsLoaded;
    atomic_bool _contactsDirty;
    BOOL _simIdentitiesLoaded;
    NSTimeInterval _lastSIMLoadTime;
    NSDictionary<NSString *, NXSIMIdentity *> *_simIdentityMap;
    NSArray<NXSIMIdentity *> *_activeSIMList;
    double _lastDBMtime;
    double _lastWALMtime;
    NSTimeInterval _lastFallbackLoadTime;
    NSMutableDictionary<NSString *, NSNumber *> *_deletedTombstones;
    atomic_uint_fast64_t _searchGeneration;
    int _darwinNotifyToken;
}

@property (atomic, assign, readwrite) NSUInteger totalCount;
@property (atomic, assign, readwrite) NSUInteger systemCount;
@property (atomic, assign, readwrite) BOOL archiveEnabled;
@property (atomic, assign, readwrite) BOOL hasMultipleSIMs;
@property (atomic, copy, readwrite) NSArray<NXSIMIdentity *> *availableSIMs;
@property (atomic, copy, readwrite) NSString *dataSourceDescription;
@property (atomic, copy, readwrite, nullable) NSString *lastErrorMessage;
@property (atomic, assign, readwrite) BOOL isLoading;

+ (double)mtimeForPath:(NSString *)path;
+ (nullable NSString *)normalizedUUIDString:(nullable id)raw;
- (void)setCachedRecordsSnapshot:(NSArray<NXCallRecord *> *)records;
- (nullable NXContactInfo *)resolveContactForAddress:(nullable NSString *)address normalizedDigits:(NSString *)digits;
- (nullable NSString *)preferredSIMUUIDFromLocalUUID:(nullable NSString *)localUUID outgoingUUID:(nullable NSString *)outgoingUUID;
- (void)applySIMInfoToRecord:(NXCallRecord *)rec;
- (void)loadSynchronouslyIfNeededForce:(BOOL)force;
- (void)recordDeletedTombstones:(NSSet<NSString *> *)keys;

@end

@interface NXCallHistoryEngine (Storage)

+ (nullable id)safeValueForObject:(id)obj key:(NSString *)key;
+ (nullable NSString *)stringFromSQLiteStatement:(sqlite3_stmt *)stmt column:(int)col;
+ (nullable NSString *)uuidStringFromSQLiteStatement:(sqlite3_stmt *)stmt column:(int)col;
- (nullable sqlite3 *)openArchiveDatabase;
- (nullable NSArray<NXCallRecord *> *)loadFromSQLiteWithError:(NSString * _Nullable * _Nonnull)outError;
- (nullable NSArray<NXCallRecord *> *)loadFromCHManagerWithError:(NSString * _Nullable * _Nonnull)outError;
- (nullable NSArray<NXCallRecord *> *)syncAndLoadArchiveWithSystemRecords:(nullable NSArray<NXCallRecord *> *)systemRecords;

@end

NS_ASSUME_NONNULL_END
