#!/bin/zsh
# CallSearch 真机诊断脚本：
#   bash diag.sh           # 检查进程、系统/归档库文件状态、触发并打印运行快照
#   bash diag.sh --launch  # 若 MobilePhone 未运行则先拉起电话 App 再采集快照
set -e

SSH="${PHONE_SSH:-$HOME/MyProjects/iOS/tools/phone-ssh.py}"

if [[ "$1" == "--launch" ]]; then
    python3 "$SSH" execl 'pidof MobilePhone >/dev/null 2>&1 || (uiopen com.apple.mobilephone 2>/dev/null || true; sleep 2)'
fi

printf '=== 1. Processes ===\n'
python3 "$SSH" execl '
for proc in MobilePhone CallHistorySyncHelper; do
  p=$(pidof "$proc" 2>/dev/null || true)
  printf "%-24s: %s\n" "$proc" "${p:-not running}"
done
'

printf '\n=== 2. Databases ===\n'
python3 "$SSH" execl '
SYS=/private/var/mobile/Library/CallHistoryDB/CallHistory.storedata
ARCH=/private/var/mobile/Library/CallHistoryDB/nx_call_archive.sqlite
ls -lh "$SYS" "$ARCH" 2>/dev/null || true
'

printf '\n=== 3. Runtime Snapshot (Darwin notify -> nxcallsearch_diag.json) ===\n'
python3 "$SSH" execl '
NOTIFY=$(command -v notifyctl || command -v notifyutil || true)
if [ -z "$NOTIFY" ]; then
  echo "(missing notifyctl/notifyutil on device)"
  exit 0
fi
rm -f /tmp/nxcallsearch_diag.json /private/tmp/nxcallsearch_diag.json 2>/dev/null || true
"$NOTIFY" -p com.starmoor.callsearch.diag 2>/dev/null || true
sleep 0.5
FOUND=0
for p in /tmp/nxcallsearch_diag.json /private/tmp/nxcallsearch_diag.json; do
  if [ -f "$p" ]; then
    echo "--- $p ---"
    cat "$p"
    FOUND=1
    break
  fi
done
if [ "$FOUND" -eq 0 ]; then
  echo "(no snapshot written: MobilePhone may not be running; retry with --launch)"
fi
'
