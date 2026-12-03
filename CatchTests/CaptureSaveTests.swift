import XCTest
import UIKit
@testable import Catch

/// 촬영 직후 저장 경로 — 서버를 걷어낸 뒤 이 경로만 남았으므로, 여기서 실패하면 채집이 통째로 사라진다.
@MainActor
final class CaptureSaveTests: XCTestCase {

    private func solidImage(_ size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { c in
            UIColor.systemTeal.setFill(); c.fill(CGRect(origin: .zero, size: size))
        }
    }

    func testCaptureWritesBothFilesAndAppearsInList() async throws {
        let repo = CatchRepository.shared
        let before = repo.localCatches().count

        let c = try await repo.capture(image: solidImage(CGSize(width: 900, height: 1200)))
        defer { Task { await repo.delete(c) } }

        XCTAssertNotNil(c.caughtAt, "찍은 날짜가 없으면 달력에 안 붙는다")
        XCTAssertTrue(repo.hasLocalImage(c), "표시용 파일이 없으면 항아리에서 사라진다")
        XCTAssertEqual(repo.localCatches().count, before + 1)
        XCTAssertTrue(repo.localCatches().contains { $0.id == c.id })

        let full = await repo.image(at: c.imagePath)
        XCTAssertNotNil(full)
        XCTAssertLessThanOrEqual(max(full!.size.width, full!.size.height), 1024)

        let body = await repo.bodyImage(for: c)
        XCTAssertNotNil(body)
        XCTAssertLessThanOrEqual(max(body!.size.width, body!.size.height), 256)
    }

    func testCaptureSurvivesReload() async throws {
        let repo = CatchRepository.shared
        let c = try await repo.capture(image: solidImage(CGSize(width: 400, height: 400)))
        defer { Task { await repo.delete(c) } }
        // 매니페스트를 다시 읽어도 그대로 있어야 한다(앱을 껐다 켠 것과 같다).
        XCTAssertTrue(repo.localCatches().contains { $0.id == c.id })
        XCTAssertEqual(repo.caughtDate(for: c)?.timeIntervalSinceNow ?? -999, 0, accuracy: 60)
    }

    func testCleanupRemovesOnlyTheBrokenEntry() async throws {
        // 설정의 "정리" — 사진이 사라진 항목만 지우고 멀쩡한 건 건드리지 않아야 한다.
        let repo = CatchRepository.shared
        let good = try await repo.capture(image: solidImage(CGSize(width: 200, height: 200)))
        let broken = try await repo.capture(image: solidImage(CGSize(width: 200, height: 200)))
        defer { Task { await repo.delete(good); await repo.delete(broken) } }

        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("catchimages")
        for path in [broken.imagePath, broken.bodyPath].compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(path.replacingOccurrences(of: "/", with: "_")))
        }

        XCTAssertEqual(repo.missingImageCount(), 1)
        XCTAssertEqual(repo.removeMissingImageEntries(), 1)
        XCTAssertFalse(repo.localCatches().contains { $0.id == broken.id })
        XCTAssertTrue(repo.localCatches().contains { $0.id == good.id }, "멀쩡한 스티커까지 지우면 안 된다")
    }

    func testDeleteRemovesEntryAndFiles() async throws {
        let repo = CatchRepository.shared
        let c = try await repo.capture(image: solidImage(CGSize(width: 300, height: 300)))
        await repo.delete(c)
        XCTAssertFalse(repo.localCatches().contains { $0.id == c.id })
        XCTAssertFalse(repo.hasLocalImage(c))
    }
}
