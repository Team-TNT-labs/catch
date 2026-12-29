import Foundation
import PostHog

/// PostHog 래퍼. 사진·스티커 제목·폴더 이름은 절대 보내지 않는다 — 행동과 개수만.
@MainActor
enum Analytics {
    // 앱에 넣는 쓰기 전용 토큰이라 공개돼도 데이터를 읽을 수 없다.
    private static let projectToken = "phc_xPgTWTpvx9SJZy6rf2EFBfXGiWUmEwRW7nhQ5FMXDC5h"
    private static let host = "https://us.i.posthog.com"

    /// 결제 화면을 연 진입점. 구매 이벤트에 함께 실어 어디서 전환됐는지 본다.
    private static var paywallTrigger: String?

    static func start() {
        // 개발·테스트 실행이 통계에 섞이지 않게 디버그에선 끈다. 확인할 때만 실행 인자 -analytics 로 켠다.
        // (setup 전의 capture·register 는 SDK가 무시한다.)
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-analytics") else { return }
        #endif
        let config = PostHogConfig(projectToken: projectToken, host: host)
        config.captureScreenViews = false            // SwiftUI 화면 이름은 쓸모가 없어 직접 보낸다
        config.captureAutocaptureElementText = false // 화면 글(스티커 제목 등)이 실리지 않게
        #if DEBUG
        config.debug = true
        #endif
        PostHogSDK.shared.setup(config)
        AdAttribution.resolveOnce()
    }

    /// 통계 삭제를 요청할 때 필요한 설치 식별자. 통계가 꺼져 있으면 빈 문자열.
    static var installId: String { PostHogSDK.shared.getDistinctId() }

    static func capture(_ event: String, _ properties: [String: Any] = [:]) {
        PostHogSDK.shared.capture(event, properties: properties)
    }

    static func paywallShown(_ trigger: String) {
        paywallTrigger = trigger
        capture("paywall_shown", ["trigger": trigger])
    }

    static func purchase(_ event: String, _ properties: [String: Any]) {
        var props = properties
        props["trigger"] = paywallTrigger
        capture(event, props)
    }

    /// 이후 모든 이벤트에 Pro 여부를 붙인다.
    static func setPro(_ isPro: Bool) {
        PostHogSDK.shared.register(["is_pro": isPro])
    }
}
