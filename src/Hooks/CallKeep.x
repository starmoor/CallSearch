#import <Foundation/Foundation.h>
#import <objc/runtime.h>

@interface CallHistoryDBPrivacyPruner : NSObject
@end

%group CallKeepHook

%hook CallHistoryDBPrivacyPruner

- (void)prune {
    // Blocked to retain full call history permanently
}

- (void)pruneSync {
    // Blocked to retain full call history permanently
}

- (NSUInteger)pruneCallsWithPredicate:(id)predicate {
    return 0;
}

%end

%end

%ctor {
    @autoreleasepool {
        if (objc_getClass("CallHistoryDBPrivacyPruner") != Nil) {
            %init(CallKeepHook);
        }
    }
}
