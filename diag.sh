#!/bin/zsh
# CallSearch 真机诊断脚本：
#   bash diag.sh           # 触发并打印 MobilePhone 运行态 JSON 快照
#   bash diag.sh --launch  # 先拉起电话 App 再采集快照
set -e

SSH="${PHONE_SSH:-$HOME/MyProjects/iOS/tools/phone-ssh.py}"

if [[ "$1" == "--launch" ]]; then
    python3 "$SSH" execl 'uiopen --bundleid com.apple.mobilephone 2>/dev/null || true; sleep 2'
fi

printf '=== CallSearch Runtime Snapshot ===\n'
python3 "$SSH" execl '
NOTIFY=$(command -v notifyctl || command -v notifyutil || true)
if [ -z "$NOTIFY" ]; then
  echo "(missing notifyctl/notifyutil on device)"
  exit 0
fi
rm -f /tmp/nxcallsearch_diag.json /private/tmp/nxcallsearch_diag.json 2>/dev/null || true
find /private/var/mobile/Containers/Data/Application -maxdepth 3 -name "nxcallsearch_diag.json" -delete 2>/dev/null || true

"$NOTIFY" -p com.starmoor.callsearch.diag 2>/dev/null || true
sleep 0.6

SNAP=""
for p in /tmp/nxcallsearch_diag.json /private/tmp/nxcallsearch_diag.json; do
  if [ -f "$p" ]; then SNAP="$p"; break; fi
done
if [ -z "$SNAP" ]; then
  SNAP=$(find /private/var/mobile/Containers/Data/Application -maxdepth 3 -name "nxcallsearch_diag.json" 2>/dev/null | head -n 1 || true)
fi

if [ -n "$SNAP" ] && [ -f "$SNAP" ]; then
  echo "--- $SNAP ---"
  cat "$SNAP"
else
  echo "(no snapshot written: MobilePhone may not be running; retry with --launch)"
fi
'
