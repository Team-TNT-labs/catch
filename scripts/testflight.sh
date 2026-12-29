#!/usr/bin/env bash
# TestFlight 내부 테스트 업로드. tntworks 배포 러너가 이 파일을 찾아 직접 실행한다 (CAT-11).
# 러너에는 Xcode 계정과 배포 인증서가 없어 App Store Connect API 키로 Apple 클라우드 서명을 쓴다.
# 러너의 bash 는 3.2 다.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_ID=6783378379
for v in ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH; do
  [ -n "$(printenv "$v")" ] || { echo "비밀값이 없습니다: $v" >&2; exit 1; }
done
[ -f "$ASC_KEY_PATH" ] || { echo "ASC_KEY_PATH 가 파일이 아닙니다 (비밀값 종류를 '파일'로 넣으세요)" >&2; exit 1; }
export ASC_PRIVATE_KEY_PATH="$ASC_KEY_PATH"   # asc 는 이 이름으로 키를 찾는다
export ASC_TIMEOUT="${ASC_TIMEOUT:-120s}"
AUTH=(-allowProvisioningUpdates
      -authenticationKeyPath "$ASC_KEY_PATH"
      -authenticationKeyID "$ASC_KEY_ID"
      -authenticationKeyIssuerID "$ASC_ISSUER_ID")

OUT=build/testflight
rm -rf "$OUT"
mkdir -p "$OUT"

xcode() {  # 로그는 파일로 두고 실패했을 때만 오류를 보여 준다
  local log="$OUT/$1.log"; shift
  xcodebuild "$@" > "$log" 2>&1 || { grep -E 'error:|\*\* ' "$log" | head -20 >&2; tail -20 "$log" >&2; exit 1; }
}

VERSION=$(awk -F'"' '/^ *MARKETING_VERSION:/{print $2; exit}' project.yml)
BUILD=$(asc builds next-build-number --app "$APP_ID" --version "$VERSION" --platform IOS --output json \
        | python3 -c 'import json,sys; print(json.load(sys.stdin)["nextBuildNumber"])')
[ -n "$VERSION" ] && [ -n "$BUILD" ] || { echo "버전이나 빌드 번호를 읽지 못했습니다" >&2; exit 1; }
echo "아카이브: $VERSION ($BUILD)"

xcode archive archive -project Catch.xcodeproj -scheme Catch -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$OUT/Catch.xcarchive" \
  "${AUTH[@]}" CURRENT_PROJECT_VERSION="$BUILD"

cat > "$OUT/ExportOptions.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>destination</key><string>export</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>method</key><string>app-store-connect</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>RP5GZ99V95</string>
  <key>uploadSymbols</key><true/>
</dict></plist>
PLIST

echo "배포 서명"
xcode export -exportArchive -archivePath "$OUT/Catch.xcarchive" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" -exportPath "$OUT/export" "${AUTH[@]}"

echo "업로드 (Apple 처리까지 기다림)"
# 내부 그룹은 모든 빌드를 자동으로 받으므로 --group 을 붙이지 않는다 (붙이면 거부된다).
ASC_TIMEOUT=30m asc builds upload --app "$APP_ID" --ipa "$OUT/export/Catch.ipa" --wait
echo "빌드 $VERSION ($BUILD)"
