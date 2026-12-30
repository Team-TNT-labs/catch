#!/bin/bash
# tntworks 파이프라인 "ASO 앱"(러너)이 main 의 tools/aso·store/metadata 변경마다 돌린다.
# 맥미니 tntagent 계정으로, 저장소 루트(배포할 sha 의 worktree)에서 실행된다.
#   1. tools/aso 와 store/metadata 를 ~/catch-aso/app 으로 바꿔 넣는다 (launchd 가 매일 06:30 에 여기서 돈다)
#   2. 프로젝트 비밀값 CATCH_ASO_TOKEN 이 있으면 ~/catch-aso/.env 를 다시 쓴다
#      CATCH_ASO_ASC_KEY_ID·CATCH_ASO_ASC_ISSUER_ID·CATCH_ASO_ASC_KEY_B64 도 있으면 App Store 전환 지표용 키를 넣는다
#   3. 기록이 있으면 수집 없이 요약·HTML 을 다시 올려 바뀐 화면·키워드 목록을 바로 반영한다
set -euo pipefail
ROOT="$(pwd)"
DEST="${ASO_HOME:-$HOME/catch-aso}"
mkdir -p "$DEST/app.new/tools" "$DEST/app.new/store" "$DEST/history" "$DEST/logs"
cp -R "$ROOT/tools/aso" "$DEST/app.new/tools/"
cp -R "$ROOT/store/metadata" "$DEST/app.new/store/"
echo "${TNTWORKS_SHA:-unknown}" > "$DEST/app.new/REVISION"
rm -rf "$DEST/app.old"; [ -d "$DEST/app" ] && mv "$DEST/app" "$DEST/app.old"
mv "$DEST/app.new" "$DEST/app" && rm -rf "$DEST/app.old"
chmod 700 "$DEST"
echo "설치: $DEST/app ($(cat "$DEST/app/REVISION"))"

if [ -n "${CATCH_ASO_TOKEN:-}" ]; then
  umask 077
  printf 'TNTWORKS_URL=%s\nASO_SLUG=catch-aso\nTNTWORKS_TOKEN=%s\n' "${CATCH_ASO_URL:-https://api.tntlabs.dev}" "$CATCH_ASO_TOKEN" > "$DEST/.env"
  echo "토큰: 프로젝트 비밀값으로 .env 갱신"
  if [ -n "${CATCH_ASO_ASC_KEY_ID:-}" ] && [ -n "${CATCH_ASO_ASC_ISSUER_ID:-}" ] && [ -n "${CATCH_ASO_ASC_KEY_B64:-}" ]; then
    # asc 가 환경 변수만으로 인증한다. 키 파일을 따로 두지 않는다
    printf 'ASC_KEY_ID=%s\nASC_ISSUER_ID=%s\nASC_PRIVATE_KEY_B64=%s\n' \
      "$CATCH_ASO_ASC_KEY_ID" "$CATCH_ASO_ASC_ISSUER_ID" "$(printf '%s' "$CATCH_ASO_ASC_KEY_B64" | tr -d ' \n')" >> "$DEST/.env"
    echo "App Store Connect 키: .env 에 넣음 (전환 지표 수집)"
  else
    echo "App Store Connect 키 없음: 전환 지표는 건너뛴다"
  fi
fi
[ -s "$DEST/.env" ] || { echo "토큰 없음: 프로젝트 비밀값 CATCH_ASO_TOKEN 을 넣고 다시 배포한다"; exit 1; }

# 설치 전에 다른 곳에서 잰 기준선. 이미 있는 날짜는 덮지 않는다
for f in "$DEST/app/tools/aso/baseline/"*.json; do
  [ -e "$f" ] && [ ! -e "$DEST/history/$(basename "$f")" ] && cp "$f" "$DEST/history/"
done

if ls "$DEST/history/"*.json >/dev/null 2>&1; then
  set -a; . "$DEST/.env"; set +a
  ASO_DATA_DIR="$DEST" /opt/homebrew/bin/python3 "$DEST/app/tools/aso/aso.py" --no-collect
else
  echo "기록 없음: 첫 수집은 launchd(06:30) 또는 launchctl kickstart 로"
fi
