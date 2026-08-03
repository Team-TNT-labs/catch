import SwiftUI

/// 누끼가 깔끔하지 않을 때 손가락으로 불필요한 부분을 지우는 도구.
/// - 확정된 지움은 비트맵(`working`)에 구워두고, 라이브로는 진행 중인 한 획만 그려 가볍게.
/// - 제스처는 명시적 좌표공간("edit")으로 받아 이미지 사각형 기준으로 정확히 매핑.
struct EraseView: View {
    let image: UIImage
    var onDone: (UIImage) -> Void
    var onCancel: () -> Void

    @State private var working: UIImage           // 지금까지 지운 결과(비트맵)
    @State private var current: [CGPoint] = []     // 진행 중 한 획(이미지 사각형 로컬 좌표)
    @State private var undo: [UIImage] = []        // 되돌리기 스냅샷
    @State private var sliderPos: CGFloat = 0       // 슬라이더 위치(0...1) — brush의 단일 진실원본
    @State private var showPreview = true           // 크기 미리보기 원 표시 여부(진입 시 1회 노출)
    @State private var previewToken = 0             // 지연 숨김의 경합 방지용

    /// 브러시 반지름(pt) 범위. 최소값은 세밀한 다듬기가 가능하도록 작게 잡는다.
    private static let brushMin: CGFloat = 2
    private static let brushMax: CGFloat = 56

    /// 브러시 크기 조절을 멈춘 뒤 미리보기 원이 사라지기까지의 시간(ns).
    private static let previewLingerNs: UInt64 = 900_000_000

    /// 슬라이더 위치(0...1) → 브러시 반지름(pt). 제곱 곡선이라 작은 쪽 눈금이 넓게 퍼져
    /// 2~10pt 구간을 손가락으로 정확히 집을 수 있다(선형이면 이 구간이 슬라이더의 15%뿐).
    private static func brush(at t: CGFloat) -> CGFloat { brushMin + (brushMax - brushMin) * t * t }

    /// `brush(at:)`의 역함수.
    private static func slider(for brush: CGFloat) -> CGFloat {
        sqrt(min(max((brush - brushMin) / (brushMax - brushMin), 0), 1))
    }

    private var brush: CGFloat { Self.brush(at: sliderPos) }

    init(image: UIImage, onDone: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
        self.image = image
        self.onDone = onDone
        self.onCancel = onCancel
        _working = State(initialValue: image)
        _sliderPos = State(initialValue: Self.slider(for: 20))
    }

    var body: some View {
        GeometryReader { geo in
            let rect = fittedRect(image.size, in: geo.size)

            ZStack {
                Color.black.ignoresSafeArea()

                ZStack {
                    CheckerBackground()
                    Image(uiImage: working).resizable()
                        .overlay {
                            Canvas { ctx, _ in draw(current, in: &ctx) }
                                .blendMode(.destinationOut)
                        }
                        .compositingGroup()
                }
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)

                // 미리보기 원은 compositingGroup "밖"에 그린다(안이면 destinationOut 대상이 되어 안 보임).
                brushPreview
                    .position(x: rect.midX, y: rect.midY)

                VStack {
                    topBar
                    Spacer()
                    bottomBar(displayWidth: rect.width)
                }
                .padding(.horizontal, 20)
                .padding(.top, deviceSafeAreaTop)
                .padding(.bottom, deviceSafeAreaBottom + 8)
            }
            // 전체화면에서 제스처를 받고, edit 좌표를 이미지 사각형 로컬로 변환.
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("edit"))
                    .onChanged { v in
                        let p = CGPoint(x: v.location.x - rect.minX, y: v.location.y - rect.minY)
                        if let last = current.last, hypot(p.x - last.x, p.y - last.y) < 1.5 { return }
                        current.append(p)
                    }
                    .onEnded { _ in commit(displayWidth: rect.width) }
            )
        }
        .coordinateSpace(name: "edit")
        .ignoresSafeArea()
        .task { await hidePreviewAfterLinger(token: previewToken) }
    }

    // MARK: - Brush size preview

    /// 이미지 중앙에 실제 지우개 크기의 원을 띄워 크기를 미리 확인시킨다.
    /// 밝은 사진/어두운 사진 모두에서 보이도록 검은 테두리 + 흰 테두리 이중선.
    private var brushPreview: some View {
        Circle()
            .fill(.white.opacity(0.16))
            .overlay(Circle().strokeBorder(.black.opacity(0.55), lineWidth: 3))
            .overlay(Circle().strokeBorder(.white.opacity(0.95), lineWidth: 1.5))
            .frame(width: brush * 2, height: brush * 2)
            .opacity(showPreview ? 1 : 0)
            .animation(.easeOut(duration: 0.18), value: showPreview)
            .allowsHitTesting(false)
    }

    /// 조절을 멈춘 뒤 잠시 두었다가 숨긴다. 그 사이 새 조절이 시작되면(token 변경) 무시.
    private func hidePreviewAfterLinger(token: Int) async {
        try? await Task.sleep(nanoseconds: Self.previewLingerNs)
        if token == previewToken { showPreview = false }
    }

    // MARK: - Drawing

    private func draw(_ stroke: [CGPoint], in ctx: inout GraphicsContext) {
        guard let first = stroke.first else { return }
        if stroke.count == 1 {
            ctx.fill(Path(ellipseIn: CGRect(x: first.x - brush, y: first.y - brush,
                                            width: brush * 2, height: brush * 2)),
                     with: .color(.black))
        } else {
            var p = Path(); p.addLines(stroke)
            ctx.stroke(p, with: .color(.black),
                       style: StrokeStyle(lineWidth: brush * 2, lineCap: .round, lineJoin: .round))
        }
    }

    /// 진행 중 획을 working 비트맵에 네이티브 해상도로 굽고 라이브 획은 비운다.
    private func commit(displayWidth: CGFloat) {
        guard !current.isEmpty, displayWidth > 0 else { current = []; return }
        undo.append(working)
        working = bake(stroke: current, into: working, displayWidth: displayWidth)
        current = []
    }

    private func bake(stroke: [CGPoint], into base: UIImage, displayWidth: CGFloat) -> UIImage {
        let scale = base.size.width / displayWidth
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = base.scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: base.size, format: format).image { c in
            base.draw(in: CGRect(origin: .zero, size: base.size))
            let cg = c.cgContext
            cg.setBlendMode(.clear)
            cg.setLineCap(.round); cg.setLineJoin(.round)
            cg.setLineWidth(brush * 2 * scale)
            guard let first = stroke.first else { return }
            if stroke.count == 1 {
                let r = brush * scale
                cg.fillEllipse(in: CGRect(x: first.x * scale - r, y: first.y * scale - r, width: r * 2, height: r * 2))
            } else {
                cg.move(to: CGPoint(x: first.x * scale, y: first.y * scale))
                for p in stroke.dropFirst() { cg.addLine(to: CGPoint(x: p.x * scale, y: p.y * scale)) }
                cg.strokePath()
            }
        }
    }

    // MARK: - Bars

    private var topBar: some View {
        HStack {
            Button("취소") { onCancel() }.foregroundStyle(.white)
            Spacer()
            Button {
                if let last = undo.popLast() { working = last }
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .foregroundStyle(undo.isEmpty ? .white.opacity(0.35) : .white)
            }
            .disabled(undo.isEmpty)
        }
        .font(.headline)
    }

    private func bottomBar(displayWidth: CGFloat) -> some View {
        HStack(spacing: 14) {
            // 슬라이더 왼쪽 끝(최소 크기) 힌트 — 실제 최소 지름과 같은 크기.
            Circle().fill(.white.opacity(0.7)).frame(width: Self.brushMin * 2, height: Self.brushMin * 2)
            Slider(value: $sliderPos, in: 0...1, onEditingChanged: { editing in
                if editing {
                    previewToken &+= 1
                    showPreview = true
                } else {
                    let token = previewToken
                    Task { await hidePreviewAfterLinger(token: token) }
                }
            })
            .tint(Theme.lime)
            Button {
                onDone(working)
            } label: {
                Image(systemName: "checkmark").font(.system(size: 18, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 48, height: 48)
                    .background(Theme.lime, in: Circle())
            }
        }
    }
}

/// 이미지 종횡비를 박스 안에 맞춘(aspect fit) 사각형(상/하단 바 여유 포함).
private func fittedRect(_ imageSize: CGSize, in box: CGSize) -> CGRect {
    guard imageSize.width > 0, imageSize.height > 0 else { return CGRect(origin: .zero, size: box) }
    let pad: CGFloat = 24
    let avail = CGSize(width: box.width - pad * 2, height: box.height - 220)
    let imgAspect = imageSize.width / imageSize.height
    let boxAspect = avail.width / max(1, avail.height)
    let size: CGSize = imgAspect > boxAspect
        ? CGSize(width: avail.width, height: avail.width / imgAspect)
        : CGSize(width: avail.height * imgAspect, height: avail.height)
    return CGRect(x: (box.width - size.width) / 2, y: (box.height - size.height) / 2,
                  width: size.width, height: size.height)
}

/// 투명 영역 표시용 체커 배경.
private struct CheckerBackground: View {
    var body: some View {
        Canvas { ctx, size in
            let s: CGFloat = 14
            let cols = Int(size.width / s) + 1, rows = Int(size.height / s) + 1
            for r in 0..<rows {
                for c in 0..<cols where (r + c) % 2 == 0 {
                    ctx.fill(Path(CGRect(x: CGFloat(c) * s, y: CGFloat(r) * s, width: s, height: s)),
                             with: .color(.white.opacity(0.10)))
                }
            }
        }
    }
}
