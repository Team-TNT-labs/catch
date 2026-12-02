import SwiftUI

/// 세션 상태에 따라 화면을 분기한다. 가입(username 설정)해야 메인 진입.
struct RootView: View {
    @StateObject private var auth = AuthService()
    @StateObject private var pro = ProStore()
    @StateObject private var locales = LocaleManager()

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch auth.state {
            case .loading:
                CatchLoader()
            case .signedOut:
                SignInView().environmentObject(auth)
            case .needsUsername:
                OnboardingUsernameView().environmentObject(auth)
            case .ready:
                MainContainerView().environmentObject(auth).environmentObject(pro).environmentObject(locales)
            }
        }
        .id(locales.refresh)                       // 언어 변경 시 전체 재구성
        .environment(\.locale, locales.locale)
        .tint(Theme.coral)
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.25), value: auth.state)
        .background(SafeAreaObserver())
        .background(HingePresenceProbe())
        // iPhone Duo 바깥 화면·가로에서 시스템이 상태바와 바를 오른쪽 세로 열로 세우는데,
        // 이 앱의 크롬은 상단 가로 바 하나뿐이라 세로 배치가 맞지 않는다. 가로 축으로 되돌린다
        // (상태바가 상단으로 가고 trailing 안전영역이 사라진다).
        .horizontalBarsOnly()
        .overlay { deviceFrame.allowsHitTesting(false) }
    }

    /// 화면 전체를 테마 라임 라인으로 두름 — iOS 26+는 실제 디스플레이 코너에 동심(Duo 안/바깥 화면 모두 정확),
    /// 그 이전은 화면 코너 반경 근사값.
    @ViewBuilder private var deviceFrame: some View {
        if #available(iOS 26, *) {
            // 모서리마다 화면의 실제 반경을 따른다 — Duo 바깥 화면처럼 힌지 쪽만 각진 D자 모양도 그대로.
            // (isUniform: true는 네 모서리를 한 값으로 묶어 D자가 사라진다.)
            // InsettableShape가 아니라 strokeBorder가 없다 — 두 배 굵기로 그으면 바깥 절반은 화면 밖, 안쪽 3.5만 보인다.
            ConcentricRectangle(corners: .concentric)
                .stroke(Theme.lime, lineWidth: 7)
                .ignoresSafeArea()
        } else {
            RoundedRectangle(cornerRadius: displayCornerRadius, style: .continuous)
                .strokeBorder(Theme.lime, lineWidth: 3.5)
                .ignoresSafeArea()
        }
    }
}

/// 이 기기에 힌지가 있는지(iPhone Duo) 알린다 — 접은 상태에서도 확인된다.
/// 예약 영역(division)은 접었을 땐 비어 있을 수 있어 기기 판별에 쓸 수 없다.
private struct HingePresenceProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        if #available(iOS 27.1, *) {
            view.addInteraction(UIHingeInteraction { _, update in
                SafeAreaStore.shared.setFoldable(update.hinge != nil)
            })
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// 창 크기·힌지 각도가 바뀔 때마다 안전영역 저장소를 갱신한다(Duo 접힘/펼침·회전).
/// inset은 레이아웃보다 늦게 자리잡는 경우가 있어 짧게 재확인한다.
private struct SafeAreaObserver: View {
    @State private var store = SafeAreaStore.shared

    var body: some View {
        GeometryReader { g in
            Color.clear
                .onAppear { refresh(g) }
                .onChange(of: g.size) { _, _ in refresh(g) }
                .onDeviceHingeChange { refresh(g) }
        }
        .ignoresSafeArea()
    }

    private func refresh(_ g: GeometryProxy) { refresh() }

    private func refresh() {
        store.refresh()
        for delay in [0.1, 0.35, 0.8, 1.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { store.refresh() }
        }
    }
}

extension View {
    /// 세로 바 배치를 끄고 상단·하단 가로 바로 되돌린다(iOS 27.1+, iPhone Duo).
    @ViewBuilder func horizontalBarsOnly() -> some View {
        if #available(iOS 27.1, *) { self.toolbarVerticalBehavior(.disabled) } else { self }
    }

    /// iOS 27.1+ 힌지 각도 변화(iPhone Duo)를 받는다. 그 이전 OS에선 아무것도 안 함.
    @ViewBuilder func onDeviceHingeChange(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 27.1, *) { self.onHingeChange { _, _ in action() } } else { self }
    }
}

/// 디바이스 디스플레이 코너 반경(없으면 근사값). UIScreen.main은 화면이 둘인 기기에서 모호하므로 씬의 화면을 본다.
private var displayCornerRadius: CGFloat {
    let screen = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.screen
    return (screen?.value(forKey: "_displayCornerRadius") as? CGFloat) ?? 55
}

