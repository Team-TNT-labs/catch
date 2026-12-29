import XCTest
@testable import Catch

final class AdAttributionTests: XCTestCase {
    func testOrganicInstall() {
        XCTAssertEqual(AdAttribution.properties(from: ["attribution": false]) as? [String: String], ["acq_source": "none"])
        XCTAssertEqual(AdAttribution.properties(from: [:]) as? [String: String], ["acq_source": "none"])
    }

    func testAppleTestResponseIsNotCountedAsAds() {
        let props = AdAttribution.properties(from: ["attribution": true, "campaignId": 1234567890])
        XCTAssertEqual(props as? [String: String], ["acq_source": "test"])
    }

    func testSearchAdsInstallKeepsIds() {
        let props = AdAttribution.properties(from: ["attribution": true, "campaignId": 42, "keywordId": 7, "countryOrRegion": "US"])
        XCTAssertEqual(props as? [String: String],
                       ["acq_source": "apple_search_ads", "asa_campaign_id": "42", "asa_keyword_id": "7", "asa_country": "US"])
    }
}
