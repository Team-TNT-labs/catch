#!/bin/bash
# iPhone Duo 바깥 화면 캡처 → raw/<슬라이드>.png (1398x2034, 그대로 IPHONE_DUO 규격).
# 접힌 시뮬레이터의 바깥 화면이 `simctl io --display 1`. 화면 이동은 agent-device 로 한다.
#   store/shots/capture.sh
# 찍은 뒤: python3 store/shots/compose-all.py → store/shots/upload.sh
set -euo pipefail
cd "$(dirname "$0")"
# 전용 시뮬레이터 — 다른 앱의 라이브 액티비티 같은 군더더기가 끼지 않는다.
# PROFILE=iphone 이면 일반 아이폰 6.5" 세트에 더할 달력 한 장만 찍는다.
#   PROFILE=iphone store/shots/capture.sh
BUNDLE=com.tntlabs.catch
if [ "${PROFILE:-duo}" = iphone ]; then
    DEV="Catch 65 Shots"; RAW=raw-iphone
else
    DEV="Catch Duo Shots"; RAW=raw
fi
# 상태바는 애플 관례대로 9:41. simctl 이 0시대 시각을 받지 않아 기존 4장의 00:43 과는 다르다.
BAR=(--time "9:41" --batteryState charged --batteryLevel 100)
UDID=$(xcrun simctl list devices -j | python3 -c "import json,sys;d=json.load(sys.stdin);print(next(x['udid'] for v in d['devices'].values() for x in v if x['name']=='$DEV'))")
# 크게 띄울 스티커 — seed.py 가 파일 이름으로 고정해 만드는 cat.png 의 id.
HERO=694F1B59-1F3C-5512-9D98-34BE64C1A7A0

pause() { python3 -c "import time;time.sleep($1)"; }   # 샌드박스에서 sleep 이 막혀 있다
shot()  { if [ "$RAW" = raw ]; then xcrun simctl io "$UDID" screenshot --display 1 "$RAW/$1.png" >/dev/null 2>&1
          else xcrun simctl io "$UDID" screenshot "$RAW/$1.png" >/dev/null 2>&1; fi; echo "  $RAW/$1.png"; }
eid()   { agent-device snapshot -i 2>/dev/null | grep -F "\"$1\"" | head -1 | awk '{print $1}'; }
tapid() { agent-device press "$(eid "$1")" --settle >/dev/null 2>&1; pause 1; }

echo "==> $DEV ($UDID)"
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl status_bar "$UDID" override "${BAR[@]}" \
    --cellularMode active --cellularBars 4 --wifiBars 3 --operatorName "" >/dev/null

# 스토어 샷용 채집 데이터(스티커·날짜)를 깐다.
xcrun simctl terminate "$UDID" $BUNDLE 2>/dev/null || true
python3 seed.py "$UDID"
xcrun simctl launch "$UDID" $BUNDLE >/dev/null; pause 3.5
if [ "$RAW" = raw ]; then
    shot jar                           # 채집통 — 다 가라앉으면 바닥에 뭉치므로 떨어지는 중간에 찍는다
fi
pause 3
agent-device close --session default >/dev/null 2>&1 || true
agent-device open $BUNDLE --device "$DEV" --foreground >/dev/null

if [ "$RAW" = raw ]; then
    tapid "$HERO";      shot hero      # 스티커 한 장 눌러 크게
    agent-device tap 233 630 --settle >/dev/null 2>&1; pause 1   # 상세 닫기
    tapid "격자 보기";  shot grid      # 격자 보기
    tapid "캘린더";     shot calendar  # 캘린더 탭
    tapid "+2";         shot spread    # 여러 장 있는 날 펼치기
    agent-device tap 36 107 --settle >/dev/null 2>&1 || true     # 좌상단 닫기 버튼
else
    tapid "캘린더";     shot calendar65
fi
agent-device close >/dev/null 2>&1 || true
echo "==> done"
