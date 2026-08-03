import Foundation

/// 앱 내 리뷰 요청 시점 관리. (Android ReviewPrompter.kt 대응)
///
/// 조건 두 가지를 **모두** 만족할 때만 청한다.
/// 1. 아직 이 사용자에게 요청한 적이 없다.
/// 2. 방금 스티커를 추가해 보유 스티커가 [stickerThreshold]개 이상이 됐다.
///
/// StoreKit은 실제로 팝업을 띄웠는지·사용자가 뭘 눌렀는지 알려주지 않는다(1년 3회 등 자체 할당량으로
/// 조용히 무시될 수 있다). 그래서 "요청함"은 우리가 청한 시점에 기록하고 다시 시도하지 않는다.
enum ReviewPrompter {
    private static let requestedKey = "reviewRequested"

    /// 이만큼 모았으면 앱을 계속 쓸 의사가 있다고 본다.
    private static let stickerThreshold = 4

    static var hasRequested: Bool { UserDefaults.standard.bool(forKey: requestedKey) }

    /// 스티커 추가 직후 호출. 조건을 만족하면 true를 돌려주고 즉시 "요청함"으로 기록한다.
    /// (기록을 호출자에게 맡기지 않는 이유 — 표시에 실패해도 매번 다시 조르지 않기 위해.)
    static func shouldRequestAfterCatch(stickerCount: Int) -> Bool {
        guard !hasRequested, stickerCount >= stickerThreshold else { return false }
        // 디버그 빌드에선 기록하지 않아 반복 테스트가 된다(Android ReviewPrompter의 BuildConfig.DEBUG 가드와 동일).
        // 대신 스티커 4개 이상에서 잡을 때마다 팝업이 뜬다 — 개발 중엔 이게 정상.
        #if !DEBUG
        UserDefaults.standard.set(true, forKey: requestedKey)
        #endif
        return true
    }
}
