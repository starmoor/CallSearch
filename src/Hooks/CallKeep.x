#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <os/log.h>

@interface CallHistoryDBPrivacyPruner : NSObject
@end

static os_log_t NXCallKeepLog(void) {
    static os_log_t sLog = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sLog = os_log_create("com.starmoor.callsearch", "CallKeep");
    });
    return sLog;
}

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
        BOOL hasPruner = (objc_getClass("CallHistoryDBPrivacyPruner") != Nil);
        if (hasPruner) {
            %init(CallKeepHook);
        }
        os_log(NXCallKeepLog(), "[CallSearch][CallKeep] ctor: CallHistoryDBPrivacyPruner hooked=%d", hasPruner);
    }
}
