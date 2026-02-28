#!/bin/zsh
# CallSearch 真机诊断脚本：
#   bash diag.sh           # 触发并打印 MobilePhone 运行态 JSON 快照
#   bash diag.sh --launch  # 先拉起电话 App 再采集快照
#   bash diag.sh --logs    # 拉取近 5 分钟 os_log 诊断日志
set -e

SSH="${PHONE_SSH:-$HOME/MyProjects/iOS/tools/phone-ssh.py}"

if [[ "$1" == "--logs" ]]; then
    printf '=== CallSearch os_log (last 5m) ===\n'
    python3 "$SSH" execl '
if command -v log >/dev/null 2>&1; then
  log show --last 5m --predicate "subsystem == \"com.starmoor.callsearch\"" --style compact 2>/dev/null | tail -n 120 || true
else
  echo "(log CLI not available on device)"
fi
'
    exit 0
fi

if [[ "$1" == "--launch" ]]; then
    python3 "$SSH" execl 'uiopen --bundleid com.apple.mobilephone 2>/dev/null || true; sleep 2'
fi

printf '=== CallSearch Runtime Snapshot ===\n'
python3 "$SSH" execl '
MP_PID=$(pgrep -x MobilePhone 2>/dev/null | head -n 1 || true)
CH_PID=$(pgrep -x CallHistorySyncHelper 2>/dev/null | head -n 1 || true)
echo "Processes: MobilePhone=${MP_PID:-stopped} CallHistorySyncHelper=${CH_PID:-stopped}"

NOTIFY=$(command -v notifyctl || command -v notifyutil || true)
if [ -z "$NOTIFY" ]; then
  echo "(missing notifyctl/notifyutil on device)"
  exit 0
fi
rm -f /tmp/nxcallsearch_diag.json /private/tmp/nxcallsearch_diag.json 2>/dev/null || true
find /private/var/mobile/Containers/Data/Application -maxdepth 4 -name "nxcallsearch_diag.json" -delete 2>/dev/null || true

"$NOTIFY" -p com.starmoor.callsearch.diag 2>/dev/null || true
sleep 0.6

SNAP=""
for p in /tmp/nxcallsearch_diag.json /private/tmp/nxcallsearch_diag.json; do
  if [ -f "$p" ]; then SNAP="$p"; break; fi
done
if [ -z "$SNAP" ]; then
  SNAP=$(find /private/var/mobile/Containers/Data/Application -maxdepth 4 -name "nxcallsearch_diag.json" 2>/dev/null | head -n 1 || true)
fi

if [ -n "$SNAP" ] && [ -f "$SNAP" ]; then
  echo "--- $SNAP ---"
  cat "$SNAP"
else
  echo "(no snapshot written: MobilePhone may not be running; retry with --launch)"
fi
'
