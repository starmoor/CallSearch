#!/bin/zsh
# CallSearch 真机诊断脚本（Mac 端 SSH 包装）：
#   bash diag.sh           # 调用设备端 callsearch-cli doctor --runtime --json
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

CLI=$(command -v callsearch-cli || echo /usr/local/bin/callsearch-cli)
if [ -x "$CLI" ]; then
  "$CLI" doctor --runtime --json
else
  echo "(callsearch-cli not found on device; reinstall CallSearch package)"
fi
'
