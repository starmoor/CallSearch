#import <Foundation/Foundation.h>
#import "NXCallRecord.h"

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const NXCallHistoryDidChangeNotification;

@interface NXSIMIdentity : NSObject
@property (nonatomic, copy) NSString *uuid;
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy) NSString *shortLabel;
@property (nonatomic, copy, nullable) NSString *phoneNumber;
@property (nonatomic, assign) BOOL isActive;
@end

@interface NXCallHistoryEngine : NSObject

@property (atomic, assign, readonly) NSUInteger totalCount;
@property (atomic, assign, readonly) NSUInteger systemCount;
@property (atomic, assign, readonly) BOOL archiveEnabled;
@property (atomic, assign, readonly) BOOL hasMultipleSIMs;
@property (atomic, copy, readonly) NSArray<NXSIMIdentity *> *availableSIMs;
@property (atomic, copy, readonly) NSString *dataSourceDescription;
@property (atomic, copy, readonly, nullable) NSString *lastErrorMessage;
@property (atomic, assign, readonly) BOOL isLoading;

/// Thread-safe snapshot of currently cached records (empty if not loaded yet).
@property (nonatomic, copy, readonly) NSArray<NXCallRecord *> *cachedRecords;

+ (instancetype)sharedEngine;

- (void)reloadIfNeededWithCompletion:(nullable void (^)(NSUInteger totalCount, NSString * _Nullable errorMessage))completion;
- (void)forceReloadWithCompletion:(nullable void (^)(NSUInteger totalCount, NSString * _Nullable errorMessage))completion;

- (void)searchWithQuery:(nullable NSString *)query
                  scope:(NXCallSearchScope)scope
             completion:(void (^)(NSArray<NXCallRecord *> *results, NSUInteger totalCount, NSString *statusText))completion;

- (void)searchWithQuery:(nullable NSString *)query
                  scope:(NXCallSearchScope)scope
              startDate:(nullable NSDate *)startDate
                endDate:(nullable NSDate *)endDate
             completion:(void (^)(NSArray<NXCallRecord *> *results, NSUInteger totalCount, NSString *statusText))completion;

- (void)searchWithQuery:(nullable NSString *)query
                  scope:(NXCallSearchScope)scope
              startDate:(nullable NSDate *)startDate
                endDate:(nullable NSDate *)endDate
                simUUID:(nullable NSString *)simUUID
             completion:(void (^)(NSArray<NXCallRecord *> *results, NSUInteger totalCount, NSString *statusText))completion;

- (void)fetchHistoryForRecord:(NXCallRecord *)seedRecord
                        scope:(NXCallSearchScope)scope
                   completion:(void (^)(NSArray<NXCallRecord *> *records, NXCallPeerStats *stats))completion;

- (void)fetchAllRecordsWithCompletion:(void (^)(NSArray<NXCallRecord *> *records))completion;
- (void)fetchAllRecordsOnQueue:(nullable dispatch_queue_t)queue
                    completion:(void (^)(NSArray<NXCallRecord *> *records))completion;

@end

@interface NXCallHistoryEngine (Deletion)

- (void)countRecordsForAddress:(NSString *)address
                    completion:(void (^)(NSUInteger count))completion;

- (void)deleteAllRecordsForAddress:(NSString *)address
                        completion:(nullable void (^)(NSUInteger deletedCount, NSString * _Nullable errorMessage))completion;

- (void)deleteArchiveRecordsWithUniqueIds:(NSSet<NSString *> *)uniqueIds
                               completion:(nullable void (^)(NSUInteger deletedCount))completion;

- (void)deleteRecords:(NSArray<NXCallRecord *> *)records
           completion:(nullable void (^)(NSUInteger deletedCount, NSString * _Nullable errorMessage))completion;

@end

@interface NXCallHistoryEngine (Import)

/// Imports/upserts records directly into the local archive DB, reloads cache, and broadcasts cross-process change notification.
- (void)importRecordsIntoArchive:(NSArray<NXCallRecord *> *)records
                      completion:(nullable void (^)(NSUInteger importedCount, NSString * _Nullable errorMessage))completion;

@end

NS_ASSUME_NONNULL_END
