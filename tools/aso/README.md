# Catch ASO (tntworks 앱)

나라별 App Store 키워드 순위·평점을 매일 모아 tntworks 앱 페이지(사이드바 › 앱 › Catch ASO)에 올린다. Took ASO 를 옮긴 것이다. 이슈: CAT-5.

- 순위: Apple 공개 검색 API(`itunes.apple.com/search`) 상위 200개. 실제 검색 화면과 다를 수 있어 **변화로 읽는다**.
- 평점, **스토어에 실제로 나간 이름·버전**: 공개 lookup API. 이름이나 버전이 바뀐 날이 변경 기록에 남아 출시 전후를 가르는 기준이 된다.
- 저장소 문구: `store/metadata` 최신 버전 폴더. 아직 출시 전일 수 있다.
- 노출·페이지 조회·첫 다운로드: App Store Connect 분석 리포트(Discovery and Engagement·App Downloads, Standard, 일간). ONGOING 요청(`aso.py` 의 `ASC_REQUEST`)을 읽기만 한다. Apple 집계가 2~3일 늦다. 키가 없으면 이 부분만 건너뛴다.
- 추적 키워드: `keywords.json`. 서버가 요약의 속성·차트를 각각 12개까지만 받아서 나라는 10개까지다.
- `baseline/`: 맥미니에 설치하기 전에 잰 기록. 배포할 때 그 날짜 기록이 없으면 넣는다.

## 처음 설치

1. tntworks 설정 › 앱 › "매니페스트로 설치"에 `manifest.json` 을 붙여 넣고, 앱 상세에서 토큰을 발급한다.
2. Catch 프로젝트 비밀값에 넣는다.
   - `CATCH_ASO_TOKEN`: 1에서 받은 토큰
   - `CATCH_ASO_ASC_KEY_ID`, `CATCH_ASO_ASC_ISSUER_ID`, `CATCH_ASO_ASC_KEY_B64`: Took 프로젝트의 `TOOK_ASO_ASC_*` 와 같은 값. 같은 팀 키(역할 Sales and Reports)라 새로 만들지 않아도 된다.
3. Catch 프로젝트에 배포 파이프라인을 만든다: 저장소 `Team-TNT-labs/catch`, 브랜치 `main`, 경로 `tools/aso/**`·`store/metadata/**`, 러너 실행, 스크립트 `.tntworks/deploy/aso.sh`.
4. 첫 배포가 끝나면 맥미니 관리자 계정에서 예약을 등록한다.

```sh
sudo cp /Users/tntagent/catch-aso/app/tools/aso/com.tntlabs.catch-aso.plist /Library/LaunchDaemons/
sudo chown root:wheel /Library/LaunchDaemons/com.tntlabs.catch-aso.plist
sudo launchctl bootout system/com.tntlabs.catch-aso 2>/dev/null
sudo launchctl bootstrap system /Library/LaunchDaemons/com.tntlabs.catch-aso.plist
sudo launchctl kickstart system/com.tntlabs.catch-aso     # 지금 한 번 돌리기 (약 6분)
```

매일 06:30(KST)에 돈다. Took ASO(06:00)와 같은 맥미니라 Apple API 한도를 나눠 쓰지 않도록 30분 띄웠다.

## 맥미니 (tntagent 계정)

| 무엇 | 어디 |
|---|---|
| 코드·문구 | `~/catch-aso/app` (배포할 때마다 덮어씀, `REVISION` = 배포 sha) |
| 순위 기록 | `~/catch-aso/history/<날짜>.json` |
| App Store 지표 | `~/catch-aso/store/<날짜>.json`, 실패하면 `store/error.txt` |
| 토큰·키 | 프로젝트 비밀값 → 배포 때 `~/catch-aso/.env` (600) |
| 로그 | `~/catch-aso/logs/aso.log` |

로컬 시험: `ASO_DATA_DIR=/tmp/aso python3 tools/aso/aso.py --dry-run` (업로드 없이 `summary.json`, 기록이 있어야 한다)
