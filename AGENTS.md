# Catch iOS — 에이전트 지침

## TestFlight 배포 (tntworks 배포 러너)

러너에는 Xcode 계정도 배포 인증서도 없다. archive 와 export 모두 App Store Connect API 키로 Apple 클라우드 서명을 쓴다. 키는 프로젝트 비밀값 `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_PATH`(.p8 파일 경로)로 받는다. 하나라도 비어 있으면 멈추고, 값이나 키 내용을 출력하지 않는다. 인증서나 프로필을 따로 설치하지 않는다.

```bash
set -euo pipefail
for v in ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH; do
  [ -n "$(printenv "$v")" ] || { echo "missing: $v"; exit 1; }
done
export ASC_PRIVATE_KEY_PATH="$ASC_KEY_PATH"   # asc 는 이 이름으로 키를 찾는다
AUTH=(-allowProvisioningUpdates
      -authenticationKeyPath "$ASC_KEY_PATH"
      -authenticationKeyID "$ASC_KEY_ID"
      -authenticationKeyIssuerID "$ASC_ISSUER_ID")

VERSION=$(awk -F'"' '/^ *MARKETING_VERSION:/{print $2; exit}' project.yml)
BUILD=$(asc builds next-build-number --app 6783378379 --version "$VERSION" --platform IOS --output json \
        | python3 -c 'import json,sys; print(json.load(sys.stdin)["nextBuildNumber"])')

mkdir -p build
xcodebuild archive -project Catch.xcodeproj -scheme Catch -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/Catch.xcarchive \
  "${AUTH[@]}" CURRENT_PROJECT_VERSION="$BUILD"

cat > build/ExportOptions.plist <<'PLIST'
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

xcodebuild -exportArchive -archivePath build/Catch.xcarchive \
  -exportOptionsPlist build/ExportOptions.plist -exportPath build/export "${AUTH[@]}"

ASC_TIMEOUT=30m asc builds upload --app 6783378379 --ipa build/export/Catch.ipa --wait
```

- 내부 그룹 "Catch! Internal" 은 모든 빌드를 자동으로 받는다. `--group` 을 붙이면 거부된다.
- 빌드 번호는 빌드에만 넘기고 커밋하지 않는다. 이미 출시된 버전이면 업로드가 거부되니, `project.yml` 과 `project.pbxproj` 의 `MARKETING_VERSION` 을 올리는 커밋이 먼저 필요하다.
- TestFlight 업로드까지만 한다. App Store 심사 제출이나 출시는 하지 않는다.
