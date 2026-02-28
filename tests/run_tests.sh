#!/bin/zsh
set -e

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_BIN="/tmp/nxcallsearch-core-tests"

clang -fobjc-arc -Wall -Werror \
  -I"$ROOT_DIR/src/Core" \
  -I"$ROOT_DIR/src/T9" \
  "$ROOT_DIR/tests/test_core.m" \
  "$ROOT_DIR/src/Core/NXCallCoreUtils.m" \
  "$ROOT_DIR/src/Core/NXCallRecord.m" \
  "$ROOT_DIR/src/Core/NXCallHistoryEngine.m" \
  "$ROOT_DIR/src/Core/NXCallHistoryEngine+Storage.m" \
  "$ROOT_DIR/src/Core/NXCallHistoryEngine+Deletion.m" \
  "$ROOT_DIR/src/T9/NXT9SearchEngine.m" \
  -framework Foundation -framework Contacts -lsqlite3 \
  -o "$OUT_BIN"

"$OUT_BIN"
rm -f "$OUT_BIN"
