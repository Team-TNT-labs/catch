import XCTest
@testable import Catch

final class ModelCodingTests: XCTestCase {

    func testCloudCatchDecodesSnakeCaseKeys() throws {
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "owner_id": "22222222-2222-2222-2222-222222222222",
          "folder_id": null,
          "image_path": "catches/u/i.png",
          "body_path": "catches/u/i_body.png",
          "title": null,
          "is_public": true
        }
        """.data(using: .utf8)!

        let c = try JSONDecoder().decode(CloudCatch.self, from: json)
        XCTAssertEqual(c.imagePath, "catches/u/i.png")
        XCTAssertEqual(c.bodyPath, "catches/u/i_body.png")
        XCTAssertNil(c.folderId)
        XCTAssertTrue(c.isPublic)
    }

    func testCloudCatchDecodesWithoutCaughtAt() throws {
        // 예전 mine.json 에는 caught_at 이 없다. 없어도 디코딩돼야 목록이 그대로 보인다.
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "owner_id": "22222222-2222-2222-2222-222222222222",
          "image_path": "catches/u/i.png",
          "body_path": null,
          "is_public": true
        }
        """.data(using: .utf8)!

        let c = try JSONDecoder().decode(CloudCatch.self, from: json)
        XCTAssertNil(c.caughtAt)
        XCTAssertNil(c.bodyPath)
        XCTAssertEqual(c.imagePath, "catches/u/i.png")
    }
}
