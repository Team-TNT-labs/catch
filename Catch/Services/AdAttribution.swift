import AdServices
import Foundation
import PostHog

/// Apple Search Ads로 들어온 설치인지 한 번 확인해 PostHog 사람 속성으로 남긴다(Took AdAttribution과 같은 방식).
/// AdServices 토큰은 추적 동의(ATT) 없이 받는다. 이 버전 전부터 쓰던 사람도 "none"으로 남으니,
/// 유입을 볼 때는 이 버전 출시 뒤에 설치한 사람만 본다.
enum AdAttribution {
    private static let doneKey = "adAttributionChecked"
    private static let endpoint = URL(string: "https://api-adservices.apple.com/api/v1/")!
    /// 개발·TestFlight·심사 빌드에서 Apple이 돌려주는 고정 테스트 응답. 광고 유입으로 세지 않는다.
    private static let testCampaignId = "1234567890"

    static func resolveOnce() {
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        Task.detached(priority: .background) {
            guard let record = await fetchRecord() else { return }   // 다음 실행 때 다시 시도
            PostHogSDK.shared.capture("acquisition_resolved", userPropertiesSetOnce: properties(from: record))
            UserDefaults.standard.set(true, forKey: doneKey)
        }
    }

    /// 네트워크·서버 문제면 nil, 광고 유입이 아니면 빈 기록.
    private static func fetchRecord() async -> [String: Any]? {
        guard let token = try? AAAttribution.attributionToken() else { return [:] }   // 시뮬레이터 등
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(token.utf8)

        for attempt in 0..<4 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(5)) }   // 기록이 아직 없으면 404 — Apple 권고 간격
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let status = (response as? HTTPURLResponse)?.statusCode else { return nil }
            switch status {
            case 200: return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            case 404: continue
            case 400: return [:]
            default: return nil
            }
        }
        return [:]
    }

    static func properties(from record: [String: Any]) -> [String: Any] {
        guard record["attribution"] as? Bool == true else { return ["acq_source": "none"] }
        if record["campaignId"].map({ "\($0)" }) == testCampaignId { return ["acq_source": "test"] }
        var props: [String: Any] = ["acq_source": "apple_search_ads"]
        let keys = ["campaignId": "asa_campaign_id", "adGroupId": "asa_ad_group_id",
                    "keywordId": "asa_keyword_id", "adId": "asa_ad_id",
                    "countryOrRegion": "asa_country", "claimType": "asa_claim_type"]
        for (from, to) in keys {
            if let value = record[from] { props[to] = "\(value)" }
        }
        return props
    }
}
