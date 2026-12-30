import XCTest
@testable import Catch

/// 앱 안에서 언어를 바꾸면 다시 켜지 않아도 모든 문구가 새 언어로 나와야 한다.
@MainActor
final class LocalizationTests: XCTestCase {

    override func tearDown() async throws { Bundle.setLanguage(nil) }

    func testStringsFollowLanguageWithoutRelaunch() {
        for (code, folder, system) in [("en", "New Folder", "System Default"), ("ko", "새 폴더", "시스템 기본"),
                                       ("ja", "新しいフォルダ", "システム既定")] {
            Bundle.setLanguage(code)
            XCTAssertEqual(String(localized: "새 폴더", bundle: .app), folder)
            XCTAssertEqual(LanguagePickerView.displayName(for: nil), system)
        }
    }

    func testInterpolatedStringFollowsLanguage() {
        Bundle.setLanguage("en")
        XCTAssertFalse(String(localized: "촬영 실패: \("x")", bundle: .app).contains("촬영"))
        Bundle.setLanguage("ko")
        XCTAssertEqual(String(localized: "촬영 실패: \("x")", bundle: .app), "촬영 실패: x")
    }

    func testDatesFollowLanguageAndKeepRegion() {
        Bundle.setLanguage("fr")
        XCTAssertEqual(Locale.app.language.languageCode?.identifier, "fr")
        XCTAssertEqual(Locale.app.region, Locale.current.region)
        Bundle.setLanguage("zh-Hans")
        XCTAssertEqual(Locale.app.language.languageCode?.identifier, "zh")
    }

    func testManagerLocaleFollowsLanguage() {
        let manager = LocaleManager()
        defer { manager.set(nil) }
        for code in ["ko", "fr"] {
            manager.set(code)
            XCTAssertEqual(manager.locale.language.languageCode?.identifier, code)
        }
        manager.set(nil)
        XCTAssertEqual(manager.locale.language.languageCode?.identifier,
                       Bundle.systemLanguage(for: UserDefaults.standard.stringArray(forKey: "AppleLanguages") ?? []))
    }

    func testSystemLanguage() {
        for (device, app) in [(["ko-KR"], "ko"), (["fr-CA"], "fr"), (["es-MX"], "es"), (["zh-Hans-CN"], "zh-Hans"),
                              (["vi-VN"], "en"), (["pt-BR", "ja-JP"], "ja"), (["zh-Hant-TW"], "en"), ([], "en")] {
            XCTAssertEqual(Bundle.systemLanguage(for: device), app, "\(device)")
        }
    }
}
