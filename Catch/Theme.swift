import SwiftUI
import UIKit

/// SETLOG 무드 — 다크 + 모노 악센트. 대부분 iOS 기본, 몇 군데만 키치.
enum Theme {
    /// 로고 라임 — coral(악센트/CTA)·lime(브랜드 라인·스티커 림)이 공유하는 단일 색.
    private static let accentHex: UInt = 0xE3FB85

    static let ink     = Color.white
    static let muted   = Color(white: 0.55)
    static let surface = Color(white: 0.13)          // 다크 그레이 pill/카드
    static let coral   = Color(hex: accentHex)        // 메인 악센트(CTA)
    static let lime    = Color(hex: accentHex)        // 브랜드 라인 / 스티커 림
    static let grape   = Color(hex: 0xC4B0FF)

    static var background: LinearGradient {
        LinearGradient(colors: [.black, .black], startPoint: .top, endPoint: .bottom)
    }

    // SpriteKit 씬 배경(거의 검정 — 컬러 누끼가 튐)
    static let sceneTop = UIColor(white: 0.06, alpha: 1)
    static let sceneBottom = UIColor(white: 0.02, alpha: 1)
}

extension Font {
    /// 터미널/키치 악센트용 모노스페이스.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// 안전영역 저장소 — 접힘/펼침·회전으로 inset이 바뀌면 뷰가 다시 그려지도록 관찰 가능하게 publish한다.
/// (페이저가 ignoresSafeArea라 GeometryProxy 대신 키윈도우에서 읽는다. 전역 함수만 쓰면 SwiftUI가
///  의존성을 못 봐서 Duo를 접었다 펴도 상단 바 패딩이 옛 값으로 남는다.)
final class SafeAreaStore: ObservableObject {
    /// 메인 액터 밖(SwiftUI 그래프 갱신 스레드)에서도 접근하므로 lazy static 초기화에 액터 홉이 없어야 한다.
    /// (초기값으로 창을 읽으면 dispatch_once 안에서 메인 액터를 기다리다 교착으로 죽는다.)
    nonisolated(unsafe) static let shared = SafeAreaStore()

    /// 첫 레이아웃 전 기본값. 실제 값은 refresh()가 창에서 읽어 채운다.
    @Published private(set) var insets = UIEdgeInsets(top: 47, left: 0, bottom: 34, right: 0)

    /// 접히는 기기(iPhone Duo)인가 — 접힘 영역이 있으면 true(평평할 땐 비활성이라 includeInactive로 본다).
    /// Duo는 상태바가 상단 가운데~오른쪽에 모이므로 좌상단 모서리가 비어 있다.
    @Published private(set) var isFoldable = false

    private init() {}

    @MainActor
    func setFoldable(_ value: Bool) {
        if value != isFoldable { isFoldable = value }
    }

    @MainActor
    func refresh() {
        let new = UIApplication.shared.activeWindowScene?.keyWindow?.safeAreaInsets ?? insets
        if new != insets { insets = new }
    }
}

extension UIApplication {
    /// 지금 화면에 떠 있는 윈도우 씬. connectedScenes는 순서 없는 집합이라 first로 고르면
    /// 외부 디스플레이·백그라운드 씬이 걸릴 수 있다 — 활성 씬을 먼저 찾고 없으면 아무 씬이나.
    @MainActor var activeWindowScene: UIWindowScene? {
        let scenes = connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
}

/// 키윈도우 기준 안전영역 inset 네 변 전부 (ignoresSafeArea 컨텍스트에서도 정확).
/// iPhone Duo 바깥 화면처럼 상태바·카메라가 세로 열로 서는 기기는 top이 0이고 trailing이 크다 — 변마다 따로 본다.
@MainActor var deviceSafeAreaInsets: UIEdgeInsets { SafeAreaStore.shared.insets }

/// 상단 크롬(로고·버튼·천장) 기준선. 이 앱의 크롬은 항상 상단 가로 바다 —
/// 상단 inset이 0인 화면(Duo 바깥 화면)에서도 모서리에 붙지 않게 최소 12.
@MainActor var deviceSafeAreaTop: CGFloat { max(deviceSafeAreaInsets.top, 12) }

/// 좌상단이 상태바에 가리지 않는가 — Duo는 상태바가 가운데~오른쪽이라 왼쪽 위 모서리가 비어 있다.
/// 일반 iPhone은 시계가 왼쪽이라 false.
@MainActor var deviceTopLeadingIsFree: Bool { SafeAreaStore.shared.isFoldable }

/// 하단 바 아래쪽 여백 — 화면 아래 끝에서 잰 절대값. 씬의 바 충돌체도 이 값을 쓴다.
/// 홈 인디케이터 바로 위에 놓는다. 접히는 기기도 같다.
@MainActor var deviceBottomBarInset: CGFloat { deviceSafeAreaBottom + 6 }

/// 위 값을 안전영역 안에 놓인 하단 바의 패딩으로 환산(안전영역만큼 이미 떠 있으므로 뺀다).
@MainActor var deviceBottomBarPadding: CGFloat { deviceBottomBarInset - deviceSafeAreaBottom }

/// 하단 안전영역 inset(홈 인디케이터).
@MainActor var deviceSafeAreaBottom: CGFloat { deviceSafeAreaInsets.bottom }

/// 좌/우 안전영역 inset(Duo의 세로 상태바·카메라 열). 가로 패딩에 더해 크롬이 그 밑에 깔리지 않게.
@MainActor var deviceSafeAreaLeading: CGFloat { deviceSafeAreaInsets.left }
@MainActor var deviceSafeAreaTrailing: CGFloat { deviceSafeAreaInsets.right }

extension View {
    /// Liquid Glass (iOS 26+) — 하위 버전은 ultraThinMaterial 폴백.
    @ViewBuilder
    func liquidGlass<S: Shape>(_ shape: S, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }
}

extension Color {
    init(hex: UInt, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

extension UIColor {
    convenience init(hex: UInt) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

/// 통통한 알약 버튼(다크).
struct CuteButtonStyle: ButtonStyle {
    var bg: Color = Theme.coral
    var fg: Color = .black
    var height: CGFloat = 56

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.bold))
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(bg, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// 둥근 아이콘 버튼(다크 그레이 — SETLOG 하단 버튼 톤).
struct CuteIconButtonStyle: ButtonStyle {
    var bg: Color = Theme.surface
    var fg: Color = .white
    var size: CGFloat = 54

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(fg)
            .frame(width: size, height: size)
            .background(bg, in: Circle())
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: configuration.isPressed)
    }
}
