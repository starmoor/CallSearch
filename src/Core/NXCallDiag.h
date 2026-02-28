#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

#define NX_DIAG_NOTE_REQ      "com.starmoor.callsearch.diag"
#define NX_DIAG_SNAPSHOT_PATH "/tmp/nxcallsearch_diag.json"

#ifdef __cplusplus
extern "C" {
#endif

void NXCallLog(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);
void NXCallDiagInstallIfNeeded(void);
void NXCallDiagRecordHookGroup(NSString *groupName, BOOL active);
NSString * _Nullable NXCallDiagDumpSnapshotNow(void);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
