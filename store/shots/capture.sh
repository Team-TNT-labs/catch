#!/bin/bash
# iPhone Duo 바깥 화면 캡처 → raw/<슬라이드>.png (1398x2034, 그대로 IPHONE_DUO 규격).
# 접힌 시뮬레이터의 바깥 화면이 `simctl io --display 1`. 화면 이동은 agent-device 로 한다.
#   store/shots/capture.sh
# 찍은 뒤: python3 store/shots/compose-all.py → store/shots/upload.sh
set -euo pipefail
cd "$(dirname "$0")"
# 전용 시뮬레이터 — 다른 앱의 라이브 액티비티 같은 군더더기가 끼지 않는다.
DEV="Catch Duo Shots"; BUNDLE=com.tntlabs.catch
UDID=$(xcrun simctl list devices -j | python3 -c "import json,sys;d=json.load(sys.stdin);print(next(x['udid'] for v in d['devices'].values() for x in v if x['name']=='$DEV'))")
# 달력 샷에 쓸 대표 스티커(액션캠 — 얼굴이 없는 컷). 기기 데이터가 바뀌면 같이 바꾼다.
HERO=D4188071-629F-40B6-B209-87CCFF4013D6

pause() { python3 -c "import time;time.sleep($1)"; }   # 샌드박스에서 sleep 이 막혀 있다
shot()  { xcrun simctl io "$UDID" screenshot --display 1 "raw/$1.png" >/dev/null 2>&1; echo "  raw/$1.png"; }
eid()   { agent-device snapshot -i 2>/dev/null | grep -F "\"$1\"" | head -1 | awk '{print $1}'; }
tapid() { agent-device press "$(eid "$1")" --settle >/dev/null 2>&1; pause 1; }

echo "==> $DEV ($UDID)"
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 \
    --cellularMode active --cellularBars 4 --wifiBars 3 --operatorName "" >/dev/null

# 스토어 샷용으로 채집 날짜를 한 달에 고르게 흩어 놓는다(한 날은 3장 → +2 배지).
C=$(xcrun simctl get_app_container "$UDID" $BUNDLE data)
xcrun simctl terminate "$UDID" $BUNDLE 2>/dev/null || true
python3 - "$C/Documents/mine.json" <<'PY'
import json,sys,datetime
p=sys.argv[1]; d=json.load(open(p))
ref=datetime.datetime(2001,1,1,tzinfo=datetime.timezone.utc)
for e,day in zip(d,[2,6,6,6,11,17,23,29]):
    e['cloud']['caught_at']=(datetime.datetime(2026,12,day,3,tzinfo=datetime.timezone.utc)-ref).total_seconds()
json.dump(d,open(p,'w'))
PY
xcrun simctl launch "$UDID" $BUNDLE >/dev/null; pause 5
agent-device close --session default >/dev/null 2>&1 || true
agent-device open $BUNDLE --device "$DEV" --foreground >/dev/null

shot jar                               # 채집통 — 스티커가 바닥에 쌓인 상태
tapid "$HERO";          shot hero      # 스티커 한 장 눌러 크게
agent-device tap 233 630 --settle >/dev/null 2>&1; pause 1  # 상세 닫기
tapid "격자 보기";      shot grid      # 격자 보기
tapid "캘린더";         shot calendar  # 캘린더 탭
tapid "+2";             shot spread    # 여러 장 있는 날 펼치기
agent-device tap 36 107 --settle >/dev/null 2>&1 || true    # 좌상단 닫기 버튼
agent-device close >/dev/null 2>&1 || true
echo "==> done"
