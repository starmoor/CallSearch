#!/bin/zsh
# CallSearch 真机诊断脚本：
# 检查进程与 dylib 加载状态、触发按需运行快照并打印、核对系统 DB 与永久归档库行数。
# 用法：
#   bash diag.sh          # 完整状态诊断与快照
#   bash diag.sh --logs   # 拉取最近 5 分钟 [CallSearch] 统一日志
set -e

SSH="${PHONE_SSH:-$HOME/MyProjects/iOS/tools/phone-ssh.py}"

if [[ "$1" == "--logs" ]]; then
    echo "=== [CallSearch] recent os_log (5m) ==="
    python3 "$SSH" execl "log show --last 5m --predicate 'subsystem == \"com.starmoor.callsearch\"' --style compact 2>/dev/null | tail -n 80"
    exit 0
fi

echo "=== 1. Processes ==="
python3 "$SSH" execl "ps -ax -o pid,comm | grep -E 'MobilePhone|CallHistorySyncHelper' | grep -v grep || echo '(not running)'"

echo "\n=== 2. Databases ==="
python3 "$SSH" execl '
SYS=/private/var/mobile/Library/CallHistoryDB/CallHistory.storedata
ARCH=/private/var/mobile/Library/CallHistoryDB/nx_call_archive.sqlite
ls -lh "$SYS" "$ARCH" 2>/dev/null || true
if command -v sqlite3 >/dev/null 2>&1; then
  [ -f "$SYS" ] && echo -n "system ZCALLRECORD rows: " && sqlite3 -readonly "$SYS" "SELECT COUNT(*) FROM ZCALLRECORD;" 2>/dev/null || true
  [ -f "$ARCH" ] && echo -n "archive nx_call_archive rows: " && sqlite3 -readonly "$ARCH" "SELECT COUNT(*) FROM nx_call_archive;" 2>/dev/null || true
fi
'

echo "\n=== 3. Runtime Snapshot (Darwin notify -> /tmp/nxcallsearch_diag.json) ==="
python3 "$SSH" execl '
rm -f /tmp/nxcallsearch_diag.json
notifyutil -p com.starmoor.callsearch.diag 2>/dev/null || true
sleep 0.4
if [ -f /tmp/nxcallsearch_diag.json ]; then
  cat /tmp/nxcallsearch_diag.json
else
  echo "(no snapshot written: MobilePhone may not be running or nxcallsearch.dylib not injected)"
fi
'
