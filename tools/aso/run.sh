#!/bin/bash
# 맥미니 launchd(com.tntlabs.catch-aso, tntagent)가 매일 부른다.
# 코드는 파이프라인 "ASO 앱"이 ~/catch-aso/app 에 넣고, 기록·토큰·로그는 ~/catch-aso 에 둔다.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
data="${ASO_DATA_DIR:-$HOME/catch-aso}"
mkdir -p "$data/logs"
set -a; [ -f "$data/.env" ] && . "$data/.env"; set +a
export ASO_DATA_DIR="$data"
{
  echo "=== $(date '+%F %T') ($(cat "$here/../../REVISION" 2>/dev/null || echo '?'))"
  /opt/homebrew/bin/python3 "$here/aso.py"
  echo "exit $?"
} >> "$data/logs/aso.log" 2>&1
tail -n 3000 "$data/logs/aso.log" > "$data/logs/aso.log.tmp" && mv "$data/logs/aso.log.tmp" "$data/logs/aso.log"
