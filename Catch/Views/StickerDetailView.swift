import SwiftUI

/// 스티커 상세 — 블러 배경 위 가운데 글로우 스티커. 탭하면 닫힌다.
struct StickerDetailView: View {
    @ObservedObject private var safeArea = SafeAreaStore.shared
    let catchId: UUID
    let imagePath: String
    let ownerId: UUID
    var initialTitle: String?
    var preloaded: UIImage?
    var onClose: () -> Void

    @State private var image: UIImage?

    init(catchId: UUID, imagePath: String, ownerId: UUID,
         initialTitle: String? = nil, preloaded: UIImage? = nil, onClose: @escaping () -> Void) {
        self.catchId = catchId; self.imagePath = imagePath; self.ownerId = ownerId
        self.initialTitle = initialTitle; self.preloaded = preloaded; self.onClose = onClose
        _image = State(initialValue: preloaded)
    }

    var body: some View {
        ZStack {
            // 블러 배경(탭하면 닫힘)
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onClose() }

            // 라임 글로우
            Circle()
                .fill(RadialGradient(colors: [Theme.lime.opacity(0.5), .clear],
                                     center: .center, startRadius: 8, endRadius: 280))
                .frame(width: 560, height: 560).blur(radius: 36)
                .allowsHitTesting(false)

            stickerImage
                .padding(.leading, 24 + deviceSafeAreaLeading)
                .padding(.trailing, 24 + deviceSafeAreaTrailing)
        }
        .task {
            if image == nil { image = await loadBordered() }
        }
    }

    private var stickerImage: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                CatchLoader()
            }
        }
        .frame(maxWidth: 300, maxHeight: 340)
        .shadow(color: Theme.lime.opacity(0.5), radius: 24)
        .shadow(color: .black.opacity(0.4), radius: 12, y: 8)
    }

    private func loadBordered() async -> UIImage? {
        guard let raw = await CatchRepository.shared.image(at: imagePath) else { return nil }
        return await Task.detached(priority: .userInitiated) { raw.whiteStickerBordered().bordered }.value
    }
}
