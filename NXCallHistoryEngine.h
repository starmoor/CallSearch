#import <Foundation/Foundation.h>
#import "NXCallRecord.h"

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const NXCallHistoryDidChangeNotification;

@interface NXCallHistoryEngine : NSObject

@property (nonatomic, assign, readonly) NSUInteger totalCount;
@property (nonatomic, assign, readonly) NSUInteger systemCount;
@property (nonatomic, assign, readonly) BOOL archiveEnabled;
@property (nonatomic, copy, readonly) NSString *dataSourceDescription;
@property (nonatomic, copy, readonly, nullable) NSString *lastErrorMessage;
@property (nonatomic, assign, readonly) BOOL isLoading;

+ (instancetype)sharedEngine;

- (void)reloadIfNeededWithCompletion:(nullable void (^)(NSUInteger totalCount, NSString * _Nullable errorMessage))completion;
- (void)forceReloadWithCompletion:(nullable void (^)(NSUInteger totalCount, NSString * _Nullable errorMessage))completion;

- (void)searchWithQuery:(nullable NSString *)query
                  scope:(NXCallSearchScope)scope
             completion:(void (^)(NSArray<NXCallRecord *> *results, NSUInteger totalCount, NSString *statusText))completion;

- (void)fetchHistoryForRecord:(NXCallRecord *)seedRecord
                        scope:(NXCallSearchScope)scope
                   completion:(void (^)(NSArray<NXCallRecord *> *records, NXCallPeerStats *stats))completion;

- (void)fetchAllRecordsWithCompletion:(void (^)(NSArray<NXCallRecord *> *records))completion;

- (void)countRecordsForAddress:(NSString *)address
                    completion:(void (^)(NSUInteger count))completion;

- (void)deleteAllRecordsForAddress:(NSString *)address
                        completion:(nullable void (^)(NSUInteger deletedCount, NSString * _Nullable errorMessage))completion;

@end

NS_ASSUME_NONNULL_END
