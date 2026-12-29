# Catch iOS — 에이전트 지침

## TestFlight 배포 (tntworks 배포 러너)

`scripts/testflight.sh` 를 그대로 실행한다. `store/ship.yaml` 은 없으며 `ship-app` 스킬을 쓰지 않는다.

- 프로젝트 비밀값 `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_PATH`(.p8 파일)가 필요하다. 값이나 키 내용을 출력하지 않는다.
- 빌드 번호는 App Store Connect 의 다음 번호를 빌드에만 넘기고 커밋하지 않는다.
- 이미 출시된 버전이면 업로드가 거부된다. `project.yml` 과 `project.pbxproj` 의 `MARKETING_VERSION` 을 올리는 커밋이 먼저 필요하다.
- TestFlight 업로드까지만 한다. App Store 심사 제출이나 출시는 하지 않는다.
