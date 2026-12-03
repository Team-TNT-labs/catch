import UIKit

enum CatchError: Error { case encodingFailed }

/// 로컬 매니페스트 엔트리.
/// `synced`는 서버가 있던 시절의 필드 — 기존 mine.json을 그대로 읽기 위해 남겨 둔다(쓰지 않음).
private struct LocalCatch: Codable {
    var cloud: CloudCatch
    var synced: Bool = false
}

/// 캐치 저장 — 전부 기기 안에서 끝난다(서버 없음).
/// 표시는 항상 로컬 매니페스트(mine.json)에서 즉시.
@MainActor
final class CatchRepository {
    static let shared = CatchRepository()

    private let fm = FileManager.default

    /// 스티커 이미지 영속 저장소(Application Support — 시스템이 지우지 않고 iCloud 백업 포함).
    /// 과거 버전은 Caches에 저장해 OS 캐시 정리·기기 이전 때 이미지만 소실됐다 — 남은 파일은 최초 접근 시 이관.
    private var imagesDir: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("catchimages", isDirectory: true)
        if !fm.fileExists(atPath: base.path) {
            try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        }
        migrateLegacyCacheIfNeeded(into: base)
        return base
    }

    private var legacyCacheMigrated = false
    private func migrateLegacyCacheIfNeeded(into dest: URL) {
        guard !legacyCacheMigrated else { return }
        legacyCacheMigrated = true
        let legacy = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("catchimages", isDirectory: true)
        guard let files = try? fm.contentsOfDirectory(at: legacy, includingPropertiesForKeys: nil) else { return }
        for f in files {
            let to = dest.appendingPathComponent(f.lastPathComponent)
            if fm.fileExists(atPath: to.path) {
                try? fm.removeItem(at: f)
            } else {
                try? fm.moveItem(at: f, to: to)
            }
        }
        // 이동 실패분이 남아 있으면 다음 실행에서 재시도하도록 디렉터리를 남겨둔다.
        if (try? fm.contentsOfDirectory(atPath: legacy.path))?.isEmpty == true {
            try? fm.removeItem(at: legacy)
        }
    }

    private func imageURL(_ path: String) -> URL {
        imagesDir.appendingPathComponent(path.replacingOccurrences(of: "/", with: "_"))
    }

    // 로컬 매니페스트(내 모든 캐치)
    private var mineURL: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("mine.json")
    }
    private func loadLocal() -> [LocalCatch] {
        guard let data = try? Data(contentsOf: mineURL),
              let list = try? JSONDecoder().decode([LocalCatch].self, from: data) else { return [] }
        return list
    }
    private func saveLocal(_ list: [LocalCatch]) {
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: mineURL, options: .atomic) }
    }
    /// 즉시(동기) 로컬 캐치 목록 — 항아리 표시용.
    func localCatches(folderId: UUID? = nil) -> [CloudCatch] {
        loadLocal().map { $0.cloud }.filter { folderId == nil || $0.folderId == folderId }
    }

    /// 특정 폴더 소속 캐치만(엄격 일치). nil = 미분류(루트) 캐치.
    func localCatches(inFolder folderId: UUID?) -> [CloudCatch] {
        loadLocal().map { $0.cloud }.filter { $0.folderId == folderId }
    }

    /// 기기 고유 소유자 식별자 — 이미지 경로에만 쓴다. 한 번 만들어 영속(기존 값이 있으면 그대로).
    static let localUserId: UUID = {
        let key = "local_user_id"
        if let s = UserDefaults.standard.string(forKey: key), let id = UUID(uuidString: s) { return id }
        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: key)
        return id
    }()

    // MARK: - 촬영 직후: 로컬 즉시 저장
    @discardableResult
    func capture(image: UIImage) async throws -> CloudCatch {
        let uid = Self.localUserId
        let id = UUID()
        let uidStr = uid.uuidString.lowercased()
        let idStr = id.uuidString.lowercased()
        let imagePath = "catches/\(uidStr)/\(idStr).png"
        let bodyPath = "catches/\(uidStr)/\(idStr)_body.png"

        // 무거운 정규화·트림·PNG 인코딩은 백그라운드에서(메인스레드 블로킹 → 촬영 멈칫 방지).
        let encoded = try await Self.encode(image)
        try? encoded.full.write(to: imageURL(imagePath))
        try? encoded.body.write(to: imageURL(bodyPath))

        let cloud = CloudCatch(id: id, ownerId: uid, folderId: nil, groupId: nil,
                               imagePath: imagePath, bodyPath: bodyPath, title: nil, isPublic: true,
                               caughtAt: Date())
        var local = loadLocal()
        local.append(LocalCatch(cloud: cloud, synced: false))
        saveLocal(local)
        return cloud
    }

    /// 표시용/물리 바디용 PNG를 백그라운드에서 인코딩한다.
    private static func encode(_ image: UIImage) async throws -> (full: Data, body: Data) {
        try await Task.detached(priority: .userInitiated) {
            let normalized = image.orientationNormalized().resized(maxDimension: 1024).trimmingTransparentPixels()
            let body = normalized.resized(maxDimension: 256)
            guard let png = normalized.pngData(), let bodyPng = body.pngData() else {
                throw CatchError.encodingFailed
            }
            return (png, bodyPng)
        }.value
    }

    // MARK: - Images (로컬 캐시 우선)
    func image(at path: String) async -> UIImage? {
        let url = imageURL(path)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
    func displayImage(for c: CloudCatch) async -> UIImage? { await image(at: c.imagePath) }
    /// 항아리 표시에 쓸 로컬 파일(본문 썸네일 또는 원본)이 쓸 만한 상태인지 — 시작 투하는 로컬 파일만 본다.
    /// 파일이 없을 때뿐 아니라 0바이트로 남은 경우도 못 쓰는 것으로 본다(쓰다 만 파일).
    func hasLocalImage(_ c: CloudCatch) -> Bool {
        if let bp = c.bodyPath, isUsableFile(imageURL(bp)) { return true }
        return isUsableFile(imageURL(c.imagePath))
    }

    private func isUsableFile(_ url: URL) -> Bool {
        guard let size = (try? fm.attributesOfItem(atPath: url.path)[.size]) as? NSNumber else { return false }
        return size.intValue > 0
    }
    func bodyImage(for c: CloudCatch) async -> UIImage? {
        if let bp = c.bodyPath, let img = await image(at: bp) { return img }
        return await displayImage(for: c)
    }

    // MARK: - Delete
    func delete(_ c: CloudCatch) async {
        saveLocal(loadLocal().filter { $0.cloud.id != c.id })
        var paths = [c.imagePath]
        if let bp = c.bodyPath { paths.append(bp) }
        for p in paths { try? fm.removeItem(at: imageURL(p)) }
    }

    // MARK: - Caption(title)
    /// 캡션 저장. 빈 문자열이면 nil로.
    func setTitle(_ catchId: UUID, _ title: String?) async {
        let value = (title?.isEmpty == true) ? nil : title
        var l = loadLocal()
        if let i = l.firstIndex(where: { $0.cloud.id == catchId }) {
            l[i].cloud.title = value
            saveLocal(l)
        }
    }

    /// 폴더 배정(로컬 즉시 반영).
    func setFolder(_ catchId: UUID, folderId: UUID?) {
        var l = loadLocal()
        if let i = l.firstIndex(where: { $0.cloud.id == catchId }) {
            l[i].cloud.folderId = folderId
            saveLocal(l)
        }
    }

    /// 스티커를 찍은 날. 기록이 없는 예전 스티커는 사진 파일이 만들어진 날로 본다.
    func caughtDate(for c: CloudCatch) -> Date? {
        if let d = c.caughtAt { return d }
        for path in [c.bodyPath, c.imagePath].compactMap({ $0 }) {
            if let attrs = try? fm.attributesOfItem(atPath: imageURL(path).path),
               let d = attrs[.creationDate] as? Date { return d }
        }
        return nil
    }

    // MARK: - 달력 대표 스티커(날짜마다 한 장)
    private static let coverKey = "calendar_covers"

    private func dayKey(_ day: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    private var covers: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: Self.coverKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: Self.coverKey) }
    }

    /// 그날 달력에 보여 줄 스티커 id. 고른 적 없으면 nil(가장 최신을 쓴다).
    func coverId(on day: Date) -> UUID? {
        guard let s = covers[dayKey(day)] else { return nil }
        return UUID(uuidString: s)
    }

    func setCover(_ id: UUID, on day: Date) {
        var c = covers
        c[dayKey(day)] = id.uuidString
        covers = c
    }

    // MARK: - 복구 불가 항목 정리
    /// 목록에는 있는데 기기에서 사진을 찾을 수 없는 항목. 받아올 서버가 없어 되살릴 수 없다.
    func missingImageCount() -> Int {
        loadLocal().filter { !hasLocalImage($0.cloud) }.count
    }

    /// 위 항목들을 목록에서 지운다. 이미지가 있는 항목은 건드리지 않는다.
    @discardableResult
    func removeMissingImageEntries() -> Int {
        let list = loadLocal()
        let kept = list.filter { hasLocalImage($0.cloud) }
        guard kept.count < list.count else { return 0 }
        saveLocal(kept)
        return list.count - kept.count
    }

    // MARK: - 백업(Pro) — 단일 파일로 수집 전체 내보내기/불러오기
    struct BackupBundle: Codable {
        var version = 1
        var catches: [CloudCatch]
        var folders: [Folder]
        var images: [String: String]   // 스토리지 경로 → base64(PNG)
    }

    /// 현재 수집(스티커+폴더+이미지)을 백업 데이터로 직렬화.
    func exportBackup() async -> Data? {
        let catches = loadLocal().map { $0.cloud }
        let folders = await FolderRepository.shared.listMine()
        var images: [String: String] = [:]
        for c in catches {
            for path in [c.imagePath, c.bodyPath].compactMap({ $0 }) where images[path] == nil {
                if let d = try? Data(contentsOf: imageURL(path)) { images[path] = d.base64EncodedString() }
            }
        }
        return try? JSONEncoder().encode(BackupBundle(catches: catches, folders: folders, images: images))
    }

    /// 백업 데이터를 복원(기존 항목과 병합, 중복 id 제외).
    @discardableResult
    func importBackup(_ data: Data) async -> Bool {
        guard let bundle = try? JSONDecoder().decode(BackupBundle.self, from: data) else { return false }
        for (path, b64) in bundle.images {
            if let d = Data(base64Encoded: b64) { try? d.write(to: imageURL(path)) }
        }
        var local = loadLocal()
        let existing = Set(local.map { $0.cloud.id })
        for c in bundle.catches where !existing.contains(c.id) {
            local.append(LocalCatch(cloud: c, synced: false))
        }
        saveLocal(local)
        await FolderRepository.shared.restore(bundle.folders)
        return true
    }
}
