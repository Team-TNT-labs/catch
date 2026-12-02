import SwiftUI

/// 누끼가 깔끔하지 않을 때 손가락으로 불필요한 부분을 지우는 도구.
/// - 확정된 지움은 비트맵(`working`)에 구워두고, 라이브로는 진행 중인 한 획만 그려 가볍게.
/// - 한 손가락은 그리기, 두 손가락은 확대·이동.
struct EraseView: View {
    @ObservedObject private var safeArea = SafeAreaStore.shared
    let image: UIImage
    var onDone: (UIImage) -> Void
    var onCancel: () -> Void

    @State private var working: UIImage           // 지금까지 지운 결과(비트맵)
    @State private var current: [CGPoint] = []     // 진행 중 한 획(확대 전 이미지 사각형 로컬 좌표)
    @State private var undo: [UIImage] = []        // 되돌리기 스냅샷
    @State private var sliderPos: CGFloat = 0       // 슬라이더 위치(0...1) — brush의 단일 진실원본
    @State private var showPreview = true           // 크기 미리보기 원 표시 여부(진입 시 1회 노출)
    @State private var previewToken = 0             // 지연 숨김의 경합 방지용

    // 확대·이동(두 손가락). 브러시는 화면 기준 크기를 유지하므로 확대할수록 실제로 가늘어진다.
    @State private var zoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var transforming = false

    /// 브러시 반지름(pt) 범위. 최소값은 세밀한 다듬기가 가능하도록 작게 잡는다.
    private static let brushMin: CGFloat = 2
    private static let brushMax: CGFloat = 56

    /// 브러시 크기 조절을 멈춘 뒤 미리보기 원이 사라지기까지의 시간(ns).
    private static let previewLingerNs: UInt64 = 900_000_000

    /// 확대 배율 상한. 최소 브러시(2pt)를 8배로 보면 원본에서 사실상 픽셀 단위 다듬기가 된다.
    private static let maxZoom: CGFloat = 8

    /// 슬라이더 위치(0...1) → 브러시 반지름(pt). 제곱 곡선이라 작은 쪽 눈금이 넓게 퍼져
    /// 2~10pt 구간을 손가락으로 정확히 집을 수 있다(선형이면 이 구간이 슬라이더의 15%뿐).
    private static func brush(at t: CGFloat) -> CGFloat { brushMin + (brushMax - brushMin) * t * t }

    /// `brush(at:)`의 역함수.
    private static func slider(for brush: CGFloat) -> CGFloat {
        sqrt(min(max((brush - brushMin) / (brushMax - brushMin), 0), 1))
    }

    private var brush: CGFloat { Self.brush(at: sliderPos) }

    /// 확대 레이어 안에서 쓰는 브러시 반지름. 확대 배율로 나눠야 화면상 크기가 일정하다.
    private var contentBrush: CGFloat { brush / zoom }

    init(image: UIImage, onDone: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
        self.image = image
        self.onDone = onDone
        self.onCancel = onCancel
        _working = State(initialValue: image)
        _sliderPos = State(initialValue: Self.slider(for: 20))
    }

    var body: some View {
        GeometryReader { geo in
            // 확대하면 이미지가 사각형 밖으로 커지므로, 자르기는 상/하단 바 사이 편집 영역에서만 한다.
            let stage = stageRect(in: geo.size)
            let rect = fittedRect(image.size, in: stage)

            ZStack {
                Color.black.ignoresSafeArea()

                ZStack {
                    // 체커는 화면 고정 패턴(칸 크기 일정)이고, 이미지가 실제로 차지하는 영역만 남긴다.
                    CheckerBackground()
                        .frame(width: stage.width, height: stage.height)
                        .mask {
                            Rectangle()
                                .frame(width: rect.width, height: rect.height)
                                .scaleEffect(zoom)
                                .offset(offset)
                        }

                    // 확대는 compositingGroup "안쪽"에 둔다(그룹을 통째로 늘리면 한 번 구운 결과를
                    // 늘리는 셈이라 흐려진다).
                    ZStack {
                        Image(uiImage: working).resizable()
                        Canvas { ctx, _ in draw(current, in: &ctx) }
                            .blendMode(.destinationOut)
                    }
                    .frame(width: rect.width, height: rect.height)
                    .scaleEffect(zoom)
                    .offset(offset)
                    .compositingGroup()
                }
                .frame(width: stage.width, height: stage.height)
                .clipped()
                .position(x: stage.midX, y: stage.midY)

                // 제스처는 편집 영역 전체에서 받는다(하단 바 버튼과는 겹치지 않는 범위).
                EditGestures(
                    onDraw: { phase, p in handleDraw(phase, at: p, in: stage, rect: rect) },
                    onPinch: { scale in
                        let next = min(max(zoom * scale, 1), Self.maxZoom)
                        offset = clamped(offset, zoom: next, stage: stage, rect: rect)
                        zoom = next
                    },
                    onPan: { delta in
                        offset = clamped(CGSize(width: offset.width + delta.width,
                                                height: offset.height + delta.height),
                                         zoom: zoom, stage: stage, rect: rect)
                    },
                    onTransformBegan: {
                        transforming = true
                        current = []
                    }
                )
                .frame(width: stage.width, height: stage.height)
                .position(x: stage.midX, y: stage.midY)

                // 미리보기 원은 compositingGroup "밖"에 그린다(안이면 destinationOut 대상이 되어 안 보임).
                // 확대 레이어 밖이라 화면상 실제 브러시 크기를 그대로 보여준다.
                brushPreview
                    .position(x: stage.midX, y: stage.midY)

                VStack {
                    topBar
                    Spacer()
                    bottomBar(displayWidth: rect.width)
                }
                .padding(.leading, 20 + deviceSafeAreaLeading)
                .padding(.trailing, 20 + deviceSafeAreaTrailing)
                .padding(.top, deviceSafeAreaTop)
                .padding(.bottom, deviceSafeAreaBottom + 8)
            }
        }
        .ignoresSafeArea()
        .task { await hidePreviewAfterLinger(token: previewToken) }
    }

    // MARK: - Gestures

    /// 편집 영역 좌표 → 확대 전 이미지 사각형 로컬 좌표.
    /// 이미지는 편집 영역 중앙에 놓이고 중심 기준으로 확대되므로 그 역변환.
    private func contentPoint(_ p: CGPoint, in stage: CGRect, rect: CGRect) -> CGPoint {
        let originX = (stage.width - rect.width) / 2, originY = (stage.height - rect.height) / 2
        let cx = rect.width / 2, cy = rect.height / 2
        return CGPoint(x: cx + (p.x - originX - cx - offset.width) / zoom,
                       y: cy + (p.y - originY - cy - offset.height) / zoom)
    }

    /// 확대된 이미지가 편집 영역을 항상 덮도록 이동량을 제한.
    /// 아직 영역보다 작은 축(세로로 긴 사진의 가로 등)은 0으로 묶어 가운데 정렬을 유지한다.
    private func clamped(_ o: CGSize, zoom: CGFloat, stage: CGRect, rect: CGRect) -> CGSize {
        let maxX = max(0, (rect.width * zoom - stage.width) / 2)
        let maxY = max(0, (rect.height * zoom - stage.height) / 2)
        return CGSize(width: min(max(o.width, -maxX), maxX),
                      height: min(max(o.height, -maxY), maxY))
    }

    private func handleDraw(_ phase: DrawPhase, at p: CGPoint, in stage: CGRect, rect: CGRect) {
        let c = contentPoint(p, in: stage, rect: rect)
        switch phase {
        case .began:
            transforming = false
            current = [c]
        case .moved:
            guard !transforming else { return }
            // 최소 간격은 화면상 1.5pt 기준 — 확대할수록 촘촘히 찍어야 매끄럽다.
            if let last = current.last, hypot(c.x - last.x, c.y - last.y) < 1.5 / zoom { return }
            current.append(c)
        case .ended:
            guard !transforming else { current = []; return }
            commit(displayWidth: rect.width)
        case .cancelled:
            current = []
        }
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
        let r = contentBrush
        if stroke.count == 1 {
            ctx.fill(Path(ellipseIn: CGRect(x: first.x - r, y: first.y - r, width: r * 2, height: r * 2)),
                     with: .color(.black))
        } else {
            var p = Path(); p.addLines(stroke)
            ctx.stroke(p, with: .color(.black),
                       style: StrokeStyle(lineWidth: r * 2, lineCap: .round, lineJoin: .round))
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
        // stroke는 확대 전 좌표라 displayWidth 기준으로 원본 해상도에 매핑된다.
        let scale = base.size.width / displayWidth
        let brush = contentBrush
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
        // 확대 중일 때만 배율 칩을 띄운다(탭하면 원래 크기로).
        // 좌우 버튼 폭이 달라 같은 HStack에 넣으면 가운데가 아니므로 별도 레이어에 얹는다.
        .overlay {
            if zoom > 1.01 {
                Button {
                    zoom = 1
                    offset = .zero
                } label: {
                    Text(String(format: "%.1f×", zoom))
                        .font(.system(size: 13))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Theme.lime, in: Capsule())
                }
            }
        }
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

/// 그리기 제스처의 단계. SwiftUI DragGesture 대신 UIKit 인식기를 쓰므로 직접 정의.
private enum DrawPhase { case began, moved, ended, cancelled }

/// 한 손가락 그리기 / 두 손가락 확대·이동을 서로 간섭 없이 나눠 받는 제스처 호스트.
/// SwiftUI 제스처만으로는 "두 손가락 팬"을 한 손가락 드래그와 구분할 수 없어 UIKit으로 내려간다.
private struct EditGestures: UIViewRepresentable {
    var onDraw: (DrawPhase, CGPoint) -> Void
    var onPinch: (CGFloat) -> Void      // 배율 증분
    var onPan: (CGSize) -> Void         // 이동 증분(pt)
    var onTransformBegan: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true

        let draw = DrawGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.handleDraw(_:)))
        let pinch = UIPinchGestureRecognizer(target: context.coordinator,
                                             action: #selector(Coordinator.handlePinch(_:)))
        let pan = UIPanGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 2
        pan.maximumNumberOfTouches = 2

        for g in [draw, pinch, pan] as [UIGestureRecognizer] {
            g.delegate = context.coordinator
            view.addGestureRecognizer(g)
        }
        return view
    }

    /// 클로저가 최신 @State를 읽도록 body 재평가 때마다 갈아끼운다.
    func updateUIView(_ uiView: UIView, context: Context) { context.coordinator.parent = self }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: EditGestures

        init(_ parent: EditGestures) { self.parent = parent }

        @objc func handleDraw(_ g: DrawGestureRecognizer) {
            switch g.state {
            case .began: parent.onDraw(.began, g.lastLocation)
            case .changed: parent.onDraw(.moved, g.lastLocation)
            case .ended: parent.onDraw(.ended, g.lastLocation)
            case .cancelled, .failed: parent.onDraw(.cancelled, g.lastLocation)
            default: break
            }
        }

        @objc func handlePinch(_ g: UIPinchGestureRecognizer) {
            switch g.state {
            case .began: parent.onTransformBegan()
            case .changed:
                parent.onPinch(g.scale)
                g.scale = 1   // 증분으로 소비
            default: break
            }
        }

        @objc func handlePan(_ g: UIPanGestureRecognizer) {
            switch g.state {
            case .began: parent.onTransformBegan()
            case .changed:
                let t = g.translation(in: g.view)
                parent.onPan(CGSize(width: t.x, height: t.y))
                g.setTranslation(.zero, in: g.view)   // 증분으로 소비
            default: break
            }
        }

        /// 확대와 이동은 동시에(확대하며 위치도 잡을 수 있게). 그리기는 두 번째 손가락이 닿는 순간
        /// 스스로 취소되므로 서로 배타 설정을 걸 필요가 없다.
        func gestureRecognizer(_: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }
    }
}

/// 한 손가락만 추적하는 즉시-시작 인식기(SwiftUI의 `minimumDistance: 0` 드래그 대응).
/// 두 번째 손가락이 닿으면 즉시 취소되어 확대·이동에 자리를 내준다.
private final class DrawGestureRecognizer: UIGestureRecognizer {
    private(set) var lastLocation: CGPoint = .zero
    private var tracked: UITouch?
    private var active: Set<UITouch> = []

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        active.formUnion(touches)
        if active.count > 1 {
            tracked = nil
            state = state == .possible ? .failed : .cancelled
            return
        }
        guard let t = touches.first else { return }
        tracked = t
        lastLocation = t.location(in: view)
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let t = tracked, touches.contains(t) else { return }
        lastLocation = t.location(in: view)
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        active.subtract(touches)
        guard let t = tracked, touches.contains(t) else { return }
        lastLocation = t.location(in: view)
        tracked = nil
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        active.subtract(touches)
        guard let t = tracked, touches.contains(t) else { return }
        tracked = nil
        state = .cancelled
    }

    override func reset() {
        super.reset()
        tracked = nil
        active.removeAll()
    }
}

/// 상/하단 바 사이의 편집 영역. 확대한 이미지가 보이는 범위이자 제스처를 받는 범위.
/// (Android는 상/하단 바 사이 `weight(1f)` 영역이 그대로 이에 해당한다.)
@MainActor private func stageRect(in box: CGSize) -> CGRect {
    let top = deviceSafeAreaTop + 48
    let bottom = deviceSafeAreaBottom + 80
    return CGRect(x: 0, y: top, width: box.width, height: max(1, box.height - top - bottom))
}

/// 이미지 종횡비를 편집 영역 안에 맞춘(aspect fit) 사각형.
private func fittedRect(_ imageSize: CGSize, in stage: CGRect) -> CGRect {
    guard imageSize.width > 0, imageSize.height > 0 else { return stage }
    let pad: CGFloat = 24
    let avail = CGSize(width: max(1, stage.width - pad * 2), height: max(1, stage.height - pad * 2))
    let imgAspect = imageSize.width / imageSize.height
    let boxAspect = avail.width / avail.height
    let size: CGSize = imgAspect > boxAspect
        ? CGSize(width: avail.width, height: avail.width / imgAspect)
        : CGSize(width: avail.height * imgAspect, height: avail.height)
    return CGRect(x: stage.midX - size.width / 2, y: stage.midY - size.height / 2,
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
