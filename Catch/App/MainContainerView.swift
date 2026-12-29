import SwiftUI
import PhotosUI

/// SETLOG식 메인 — camera / jar / friends 가로 스와이프 + Liquid Glass 바.
struct MainContainerView: View {
    @ObservedObject private var safeArea = SafeAreaStore.shared
    @EnvironmentObject private var pro: ProStore
    @EnvironmentObject private var locales: LocaleManager
    @Environment(\.requestReview) private var requestReview
    @StateObject private var holder = SceneHolder()
    @StateObject private var camera = CameraController()
    // 촬영 플로우 상태는 컨테이너가 소유 — 페이저 자식 뷰 갱신이 막히지 않도록.
    @StateObject private var flow = CameraFlowModel()
    // 달력에서 펼쳐 보는 날 — 오버레이는 컨테이너가 그린다(페이저 자식에선 레이아웃이 밀린다).
    @StateObject private var daySpread = DaySpreadSelection()

    // 스크롤 위치 = 단일 진실원천(표준 옵셔널 바인딩).
    @State private var page: CatchMode? = .jar
    /// 마지막으로 머물던 탭 — 스크롤 중 page가 잠깐 nil이 되므로 재고정 때 이 값으로 되돌린다.
    @State private var lastPage: CatchMode = .jar

    // 사진첩 피커도 컨테이너가 소유(페이저 자식 재렌더 한계 회피 — ScanRevealView와 동일).
    @State private var showPhotoPicker = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showPaywall = false

    private var capturing: Bool { flow.isCapturing }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()

            // 가로 페이저 — jar를 가운데에 둬 camera/profile 양쪽에서 드래그하면 jar로.
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    pageView(.camera) {
                        CameraFlowView(camera: camera, flow: flow, onClose: { goTo(.jar) },
                                       onPickPhoto: {
                                           if pro.isPro { showPhotoPicker = true }
                                           else { Analytics.paywallShown("photo_import"); showPaywall = true }
                                       })
                    }
                    pageView(.jar) {
                        HomeView(holder: holder)
                    }
                    pageView(.calendar) {
                        CalendarView(selection: daySpread, holder: holder)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .defaultScrollAnchor(.center)   // 3탭(camera·jar·calendar) — 첫 진입을 가운데 jar로
            .scrollPosition(id: $page)
            // jar(스티커 드래그 보호)·calendar(세로 내용 우선)에선 스와이프 잠금. 이동은 세그먼트 탭으로.
            .scrollDisabled(page == .jar || page == .calendar || holder.isGrabbing || capturing)
            .scrollIndicators(.hidden)
            .ignoresSafeArea()
            // 창 크기가 바뀌면(Duo 접힘/펼침·회전) 페이징 스크롤이 엉뚱한 페이지에 멈춘다 — 현재 페이지로 다시 고정.
            .background {
                GeometryReader { g in
                    Color.clear.onChange(of: g.size) { _, _ in repinPage() }
                }
            }

            // 하단 Liquid Glass 세그먼트
            if !capturing {
                SetlogBottomBar(selection: $page)
                    .padding(.bottom, deviceBottomBarPadding)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // ⚠️ 불변식: 촬영 결과 스캔/누끼(ScanRevealView)는 반드시 여기 — 컨테이너 레벨 — 에서 그린다.
        // 가로 페이저(ScrollView+paging)의 자식 페이지(CameraFlowView)는 한 번 렌더된 뒤
        // 관찰 상태(flow.captured) 변경에 body를 다시 그리지 않아, 페이지 안에 넣으면 화면이 안 바뀐다.
        // (셔터→스캔 전환이 안 되던 버그의 근본 원인. 절대 CameraFlowView 안으로 되돌리지 말 것.)
        .overlay {
            if let captured = flow.captured {
                ScanRevealView(
                    original: captured,
                    cutout: flow.cutout,
                    onCatch: { image in
                        flow.catchSticker(image) { c in
                            Task { await holder.add(c) }
                            goTo(.jar)
                            askReviewIfEarned()
                        }
                    },
                    onRetake: { flow.reset() }
                )
                .ignoresSafeArea()
                .transition(.opacity)
            }
            if flow.flash { Color.white.ignoresSafeArea() }
        }
        .animation(.easeInOut(duration: 0.2), value: flow.captured != nil)
        // 스티커 상세 — 시트 대신 컨테이너 오버레이(하단 바까지 덮음). 스프링으로 팝업.
        .overlay {
            if let day = daySpread.day {
                DaySpreadView(day: day, catches: daySpread.catches,
                              coverId: daySpread.coverId,
                              onPick: { daySpread.pick($0) },
                              onClose: {
                                  withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { daySpread.close() }
                              })
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: daySpread.day)
        .overlay {
            if let c = holder.focused {
                StickerDetailView(
                    catchId: c.id, imagePath: c.imagePath, ownerId: c.ownerId,
                    initialTitle: c.title, preloaded: holder.focusedImage,
                    onClose: { holder.dismissFocus() }
                )
                .transition(.scale(scale: 0.9, anchor: .center).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.82), value: holder.focused != nil)
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: page)
        .animation(.easeInOut(duration: 0.25), value: capturing)
        .alert("안내", isPresented: Binding(
            get: { flow.errorMessage != nil }, set: { if !$0 { flow.errorMessage = nil } }
        )) { Button("확인", role: .cancel) {} } message: { Text(flow.errorMessage ?? "") }
        // 폴더 편집 시트 — 컨테이너 레벨(페이저 자식은 holder 변경에 재렌더 불안정).
        .sheet(item: $holder.folderToEdit) { folder in
            let isNew = holder.isCreating(folder)
            FolderEditView(
                folder: folder,
                isNew: isNew,
                onSave: { name, shape, color, labelColor in
                    holder.folderToEdit = nil
                    Task {
                        if isNew { await holder.createFolder(name: name, shape: shape, color: color, labelColor: labelColor) }
                        else { await holder.updateFolder(folder.id, name: name, shape: shape, color: color, labelColor: labelColor) }
                    }
                },
                onDelete: { Task { await holder.deleteFolder(folder.id) } },
                onClose: { holder.folderToEdit = nil }
            )
            .environment(\.locale, locales.locale).id(locales.refresh)
        }
        // 꾹 눌러 삭제 확인 — 컨테이너 레벨(페이저 자식은 holder 변경에 재렌더 안 됨).
        .confirmationDialog(
            "이 스티커를 삭제할까요?",
            isPresented: Binding(get: { holder.pendingDeleteId != nil },
                                 set: { if !$0 { holder.cancelDelete() } }),
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                if let id = holder.pendingDeleteId { Task { await holder.confirmDelete(id) } }
            }
            Button("취소", role: .cancel) { holder.cancelDelete() }
        }
        .task { await camera.prepare() }
        .onChange(of: page, initial: true) { _, p in
            if let p {
                if p != lastPage { Analytics.capture("tab_viewed", ["tab": p.rawValue]) }
                lastPage = p
            }
            // repinPage()가 스크롤 재고정을 위해 한 프레임 nil을 쓴다 — 그때 세션을 끊으면
            // 접거나 돌릴 때마다 카메라가 검게 깜빡이고 다시 준비된다.
            guard let p else { return }
            if p == .camera { camera.startSession() } else { camera.stopSession() }
        }
        // 사진첩 → 누끼: 컨테이너에서 피커 표시·로드 후 flow에 주입(자식 onChange 의존 제거).
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .sheet(isPresented: $showPaywall) {
            PaywallView().environmentObject(pro)
                .environment(\.locale, locales.locale).id(locales.refresh)
        }
        // 설정(개발자 소개+Pro) — 페이저 자식(HomeView) 대신 컨테이너에서 표시(시트 안정).
        // ⚠️ 시트는 새 환경 계층이라 루트의 .environment(\.locale)가 닿지 않는다 → 여기서 직접 주입(언어 전환 반영).
        .sheet(isPresented: $holder.showSettings) {
            SettingsView(onRestore: { Task { await holder.reloadAll() } },
                         onBackgroundChange: { holder.scene.refreshBackground() })
                .environmentObject(pro).environmentObject(locales)
                .environment(\.locale, locales.locale).id(locales.refresh)
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                defer { photoItem = nil }
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let img = UIImage(data: data) else { return }
                flow.capturePicked(img)
            }
        }
    }

    /// 한 페이지를 부드러운 스크롤 트랜지션(살짝 페이드+스케일)으로 감싼다.
    private func pageView<Content: View>(_ id: CatchMode, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .containerRelativeFrame(.horizontal)
            .id(id)
            .scrollTransition(.interactive) { view, phase in
                view
                    .opacity(phase.isIdentity ? 1 : 0.5)
                    .scaleEffect(phase.isIdentity ? 1 : 0.94)
            }
    }

    private func goTo(_ m: CatchMode) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { page = m }
    }

    /// 레이아웃이 끝난 다음 프레임에 같은 페이지를 다시 써서 스크롤 위치를 페이지 경계에 맞춘다.
    private func repinPage() {
        let p = page ?? lastPage
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { page = nil }
        DispatchQueue.main.async {
            withTransaction(t) { page = p }
        }
    }

    /// 스티커를 처음 4개 모은 순간 딱 한 번 리뷰를 청한다(조건 판단은 ReviewPrompter).
    /// 스티커가 항아리에 떨어지는 연출이 끝난 뒤에 띄운다 — 전환과 겹치면 둘 다 망친다.
    private func askReviewIfEarned() {
        Task { @MainActor in
            let count = CatchRepository.shared.localCatches().count
            guard ReviewPrompter.shouldRequestAfterCatch(stickerCount: count) else { return }
            try? await Task.sleep(for: .seconds(1.5))
            requestReview()
        }
    }
}
