#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface NXT9Candidate : NSObject

@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, copy) NSString *address;
@property (nonatomic, copy) NSString *normalizedDigits;
@property (nonatomic, copy) NSString *strippedDigits;
@property (nonatomic, copy, nullable) NSString *subtitle;
@property (nonatomic, copy, nullable) NSString *contactIdentifier;
@property (nonatomic, assign) BOOL isContact;
@property (nonatomic, assign) NSUInteger callCount;
@property (nonatomic, strong, nullable) NSDate *lastCallDate;

@property (nonatomic, copy) NSString *t9Initials;
@property (nonatomic, copy) NSString *t9Full;
@property (nonatomic, copy) NSArray<NSNumber *> *syllableOffsets;
@property (nonatomic, copy, nullable) NSString *altT9Initials;
@property (nonatomic, copy, nullable) NSString *altT9Full;
@property (nonatomic, copy, nullable) NSArray<NSNumber *> *altSyllableOffsets;

@end

@interface NXT9SearchResult : NSObject

@property (nonatomic, strong) NXT9Candidate *candidate;
@property (nonatomic, assign) NSRange matchedNumberRange;
@property (nonatomic, assign) BOOL matchedByPinyin;
@property (nonatomic, assign) NSInteger score;

@end

@interface NXT9SearchEngine : NSObject

+ (instancetype)sharedEngine;

- (void)warmUpIfNeeded;
- (void)invalidateAndReload;
- (void)searchWithDigits:(nullable NSString *)rawInput
              completion:(void (^)(NSArray<NXT9SearchResult *> *results))completion;
- (NSDictionary<NSString *, id> *)diagnosticSnapshot;

@end

NS_ASSUME_NONNULL_END
