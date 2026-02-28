#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, NXCallDirection) {
    NXCallDirectionIncoming = 0,
    NXCallDirectionOutgoing = 1,
    NXCallDirectionMissed = 2,
};

typedef NS_ENUM(NSInteger, NXCallSearchScope) {
    NXCallSearchScopeAll = 0,
    NXCallSearchScopeMissed = 1,
    NXCallSearchScopeOutgoing = 2,
    NXCallSearchScopeIncoming = 3,
};

@interface NXCallRecord : NSObject

@property (nonatomic, assign) int64_t pk;
@property (nonatomic, copy, nullable) NSString *uniqueId;
@property (nonatomic, copy, nullable) NSString *address;
@property (nonatomic, copy) NSString *normalizedDigits;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, copy, nullable) NSString *rawDBName;
@property (nonatomic, copy, nullable) NSString *contactIdentifier;
@property (nonatomic, copy, nullable) NSString *organization;
@property (nonatomic, copy, nullable) NSString *nickname;
@property (nonatomic, copy, nullable) NSString *location;
@property (nonatomic, copy, nullable) NSString *serviceProvider;
@property (nonatomic, copy, nullable) NSString *simUUID;
@property (nonatomic, copy, nullable) NSString *simLabel;
@property (nonatomic, copy, nullable) NSString *simShortLabel;
@property (nonatomic, copy, nullable) NSString *simPhoneNumber;
@property (nonatomic, strong, nullable) NSDate *date;
@property (nonatomic, assign) NSTimeInterval duration;
@property (nonatomic, assign) NXCallDirection direction;
@property (nonatomic, assign) BOOL isVideo;

// Precomputed lowercase search fields (built lazily on first text search)
@property (nonatomic, assign, readonly) BOOL searchIndexBuilt;
@property (nonatomic, copy) NSString *searchableText;
@property (nonatomic, copy) NSString *pinyinFull;
@property (nonatomic, copy) NSString *pinyinInitials;
@property (nonatomic, copy) NSString *dateSearchText;

+ (NSString *)normalizeDigits:(nullable NSString *)raw;
+ (NSString *)stripChinaPrefix:(NSString *)digits;
+ (NSString *)formatPhoneNumber:(nullable NSString *)raw;
+ (void)computePinyinForString:(nullable NSString *)text
                          full:(NSString * _Nullable * _Nonnull)outFull
                      initials:(NSString * _Nullable * _Nonnull)outInitials;

- (BOOL)isStandardVoiceService;
- (NSString *)serviceDisplayName;
- (NSString *)directionDisplayName;
- (NSString *)formattedDuration;
- (NSString *)archiveUniqueKey;
+ (nullable NSURL *)dialURLForAddress:(nullable NSString *)address isVideo:(BOOL)isVideo;
+ (nullable NSURL *)smsURLForAddress:(nullable NSString *)address;
- (void)ensureSearchIndex;
- (void)buildSearchIndex;
- (BOOL)copySearchIndexIfUnchangedFromRecord:(NXCallRecord *)other;

@end

@interface NXCallPeerStats : NSObject

@property (nonatomic, assign) NSUInteger totalCount;
@property (nonatomic, assign) NSUInteger incomingCount;
@property (nonatomic, assign) NSUInteger outgoingCount;
@property (nonatomic, assign) NSUInteger missedCount;
@property (nonatomic, assign) NSTimeInterval totalDuration;
@property (nonatomic, strong, nullable) NSDate *firstCallDate;
@property (nonatomic, strong, nullable) NSDate *lastCallDate;

- (NSString *)formattedTotalDuration;

@end

NS_ASSUME_NONNULL_END
