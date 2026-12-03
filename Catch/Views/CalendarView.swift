import SwiftUI

/// 펼쳐 볼 날짜 — 컨테이너가 소유한다.
/// ⚠️ 전체 화면 오버레이를 페이저 자식(CalendarView) 안에서 그리면 바깥 레이아웃이 밀려
/// 하단 탭바가 화면 밖으로 내려간다. 스티커 상세·스캔과 같은 규칙으로 컨테이너에서 그린다.
@MainActor
final class DaySpreadSelection: ObservableObject {
    @Published var day: Date?
    @Published var catches: [CloudCatch] = []

    func open(_ day: Date, _ catches: [CloudCatch]) {
        self.day = day
        self.catches = catches
    }

    func close() {
        day = nil
        catches = []
    }
}

/// 날짜별 스티커 달력 — 한 달 격자에 그날 스티커가 칸보다 크게 붙는다(최신이 맨 위).
/// 칸을 누르면 그날 것들이 펼쳐진다.
struct CalendarView: View {
    @ObservedObject var selection: DaySpreadSelection
    @ObservedObject private var safeArea = SafeAreaStore.shared
    @StateObject private var model = CalendarModel()

    private let cal = Calendar.current

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 8) {
                header
                weekdays
                grid
            }
            .padding(.top, deviceSafeAreaTop + 6)
            .padding(.leading, 12 + deviceSafeAreaLeading)
            .padding(.trailing, 12 + deviceSafeAreaTrailing)
            .padding(.bottom, deviceBottomBarInset + SetlogBottomBar.pillHeight + 10)
        }
        .task { await model.load() }
    }

    // MARK: - 머리말(월 이동)

    private var header: some View {
        HStack {
            stepButton("chevron.left") { model.step(-1) }
            Spacer()
            Text(model.monthTitle)
                .font(.system(size: 19, weight: .heavy))
                .foregroundStyle(Theme.ink)
            Spacer()
            stepButton("chevron.right") { model.step(1) }
                .opacity(model.canStepForward ? 1 : 0.25)
                .disabled(!model.canStepForward)
        }
        .padding(.horizontal, 4)
    }

    private func stepButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.lime)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.surface.opacity(0.7)))
        }
    }

    private var weekdays: some View {
        HStack(spacing: 0) {
            ForEach(model.weekdaySymbols, id: \.self) { s in
                Text(s)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - 한 달 격자

    private var grid: some View {
        GeometryReader { g in
            let cols = 7
            let cell = g.size.width / CGFloat(cols)
            let rows = max(5, Int(ceil(Double(model.slots.count) / 7.0)))
            let rowH = max(58, g.size.height / CGFloat(rows))

            VStack(spacing: 0) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(0..<cols, id: \.self) { c in
                            let i = r * cols + c
                            if i < model.slots.count, let day = model.slots[i].day {
                                DayCell(day: day,
                                        catches: model.catches(on: day),
                                        isToday: cal.isDateInToday(day),
                                        width: cell, height: rowH)
                                    .onTapGesture {
                                        let items = model.catches(on: day)
                                        guard !items.isEmpty else { return }
                                        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                                            selection.open(day, items)
                                        }
                                    }
                            } else {
                                EmptySlot().frame(width: cell, height: rowH)
                            }
                        }
                    }
                    .zIndex(Double(rows - r))   // 윗줄 스티커가 아랫줄 위로 삐져나와도 잘리지 않게
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - 하루 칸

private struct DayCell: View {
    let day: Date
    let catches: [CloudCatch]
    let isToday: Bool
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            EmptySlot()

            // 칸보다 크게 붙는다 — 종이 달력에 스티커를 붙인 것처럼 경계를 넘는다.
            if !catches.isEmpty {
                // 칸의 짧은 변 기준 — 칸 안에 담기게 두고, 긴 변도 칸을 넘지 않도록 묶는다.
                StickerPile(catches: catches,
                            side: min(width, height) * 0.9,
                            limit: min(width, height))
                    .frame(width: width, height: height)
            }

            // 남은 장수는 칸 모서리에 — 더미에 붙이면 칸 밖으로 잘린다.
            if catches.count > 3 {
                Text("+\(catches.count - 3)")
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(Capsule().fill(Theme.lime))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 2)
                    .padding(.bottom, 2)
            }

            // 날짜는 스티커 위에 — 가려지면 달력 구실을 못 한다.
            Text("\(Calendar.current.component(.day, from: day))")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(isToday ? .black : Theme.muted)
                .frame(width: 17, height: 17)
                .background { if isToday { Circle().fill(Theme.lime) } }
                .padding(.leading, 3)
                .padding(.top, 3)
        }
        .frame(width: width, height: height)
        .contentShape(Rectangle())
    }
}

/// 칸 바탕 — 옅은 격자선. 스티커가 주인공이라 선은 가늘게.
private struct EmptySlot: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.03))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.white.opacity(0.09)).frame(height: 0.5)
            }
            .overlay(alignment: .trailing) {
                Rectangle().fill(Color.white.opacity(0.09)).frame(width: 0.5)
            }
    }
}

// MARK: - 겹쳐 쌓인 더미

/// 한 자리에 겹쳐 쌓인 스티커. 최신이 맨 위, 아래로 갈수록 살짝 돌아가며 작아진다.
private struct StickerPile: View {
    let catches: [CloudCatch]
    /// 스티커 폭 — 어느 스티커든 이 폭으로 맞춘다.
    let side: CGFloat
    /// 높이 상한 — 길쭉한 스티커가 칸을 넘지 않게.
    var limit: CGFloat = .greatestFiniteMagnitude

    private var shown: [CloudCatch] { Array(catches.prefix(3)) }

    var body: some View {
        ZStack {
            // 오래된 것부터 그려야 최신이 맨 위로 온다.
            ForEach(Array(shown.enumerated()).reversed(), id: \.element.id) { i, c in
                EvenWidthSticker(path: c.bodyPath ?? c.imagePath,
                                 width: side * depth(i), maxHeight: limit)
                    .rotationEffect(.degrees(angle(i)))
                    .offset(x: CGFloat(i) * side * 0.05, y: CGFloat(i) * side * 0.035)
                    .shadow(color: .black.opacity(0.5), radius: side * 0.045, x: 0, y: side * 0.02)
                    .zIndex(Double(shown.count - i))
            }

        }
    }

    /// 아래 장일수록 아주 조금씩만 작게 — 폭은 거의 같아야 한다.
    private func depth(_ i: Int) -> CGFloat { 1 - CGFloat(i) * 0.04 }

    /// 맨 위는 거의 반듯하게, 아래로 갈수록 좌우로 더 기울여 부채처럼 퍼뜨린다.
    /// 고정값이라 다시 그려도 흔들리지 않는다.
    private func angle(_ i: Int) -> Double {
        let steps: [Double] = [-3, 7, -11]
        return steps[i % steps.count]
    }
}

/// 비율이 제각각인 스티커의 '폭'을 거의 같게 맞춰 그린다.
/// 세로로 아주 긴 스티커만 높이 한도에 걸려 조금 좁아진다.
struct EvenWidthSticker: View {
    let path: String
    /// 목표 폭.
    let width: CGFloat
    /// 높이 한도(칸을 넘지 않게).
    var maxHeight: CGFloat = .greatestFiniteMagnitude

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                let size = frame(for: image.size)
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(width: size.width, height: size.height)
            } else {
                Color.clear.frame(width: width, height: width)
            }
        }
        .task(id: path) { image = await BorderedSticker.image(path: path) }
    }

    private func frame(for s: CGSize) -> CGSize {
        guard s.width > 0, s.height > 0 else { return CGSize(width: width, height: width) }
        var w = width
        var h = width * (s.height / s.width)
        let cap = min(maxHeight, width * 1.3)
        if h > cap { w *= cap / h; h = cap }
        return CGSize(width: w, height: h)
    }
}

// MARK: - 눌렀을 때 펼쳐지는 화면

struct DaySpreadView: View {
    let day: Date
    let catches: [CloudCatch]
    var onClose: () -> Void

    @State private var spread = false

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onClose() }

            VStack(spacing: 18) {
                Text(title)
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(Theme.ink)
                    .opacity(spread ? 1 : 0)

                if catches.count <= 6 {
                    grid
                } else {
                    ScrollView { grid }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                }
            }
            .padding(.horizontal, 22 + deviceSafeAreaLeading)
            .padding(.top, deviceSafeAreaTop + 12)
            .padding(.bottom, deviceBottomBarInset + SetlogBottomBar.pillHeight + 12)
        }
        .onAppear { spread = true }
    }

    private var columns: Int { catches.count <= 2 ? max(1, catches.count) : (catches.count <= 6 ? 2 : 3) }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: columns), spacing: 16) {
            ForEach(Array(catches.enumerated()), id: \.element.id) { i, c in
                EvenWidthSticker(path: c.bodyPath ?? c.imagePath, width: columns == 1 ? 200 : 120)
                    .scaleEffect(spread ? 1 : 0.5)
                    .opacity(spread ? 1 : 0)
                    .animation(.spring(response: 0.44, dampingFraction: 0.74)
                        .delay(Double(i) * 0.04), value: spread)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var title: String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("EEEEdMMM")
        return f.string(from: day)
    }
}

// MARK: - 모델

@MainActor
private final class CalendarModel: ObservableObject {
    @Published private(set) var byDay: [Date: [CloudCatch]] = [:]
    @Published private(set) var month: Date = Date()

    private let cal = Calendar.current
    private let repo = CatchRepository.shared

    /// 격자 한 칸 — 앞쪽 빈칸은 day가 nil.
    struct Slot: Hashable { let index: Int; let day: Date? }

    func load() async {
        var map: [Date: [CloudCatch]] = [:]
        for c in repo.localCatches() {
            guard repo.hasLocalImage(c), let d = repo.caughtDate(for: c) else { continue }
            map[cal.startOfDay(for: d), default: []].append(c)
        }
        // 같은 날 안에서 최신이 앞(= 맨 위).
        for (k, v) in map {
            map[k] = v.sorted { (repo.caughtDate(for: $0) ?? .distantPast) > (repo.caughtDate(for: $1) ?? .distantPast) }
        }
        byDay = map
    }

    func catches(on day: Date) -> [CloudCatch] { byDay[cal.startOfDay(for: day)] ?? [] }

    func step(_ delta: Int) {
        guard let m = cal.date(byAdding: .month, value: delta, to: month) else { return }
        withAnimation(.easeInOut(duration: 0.2)) { month = m }
    }

    var canStepForward: Bool { !cal.isDate(month, equalTo: Date(), toGranularity: .month) }

    var monthTitle: String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("yMMMM")
        return f.string(from: month)
    }

    /// 로케일 기준 요일 머리글(주 시작 요일을 따른다).
    var weekdaySymbols: [String] {
        let s = cal.shortStandaloneWeekdaySymbols
        let first = cal.firstWeekday - 1
        return Array(s[first...] + s[..<first])
    }

    /// 이번 달 격자 칸들(앞쪽 빈칸 포함).
    var slots: [Slot] {
        guard let range = cal.range(of: .day, in: .month, for: month),
              let first = cal.date(from: cal.dateComponents([.year, .month], from: month))
        else { return [] }
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        var out: [Slot] = (0..<lead).map { Slot(index: -$0 - 1, day: nil) }
        for d in range {
            if let day = cal.date(byAdding: .day, value: d - 1, to: first) {
                out.append(Slot(index: d, day: day))
            }
        }
        return out
    }
}
