import Foundation

/// 캐치 한 개. 필드 이름과 키는 기존 mine.json을 그대로 읽기 위해 바꾸지 않는다.
struct CloudCatch: Codable, Identifiable, Equatable {
    let id: UUID
    let ownerId: UUID
    var folderId: UUID?
    var groupId: UUID?
    let imagePath: String
    let bodyPath: String?
    var title: String?
    var isPublic: Bool

    enum CodingKeys: String, CodingKey {
        case id, title
        case ownerId = "owner_id"
        case folderId = "folder_id"
        case groupId = "group_id"
        case imagePath = "image_path"
        case bodyPath = "body_path"
        case isPublic = "is_public"
    }
}
