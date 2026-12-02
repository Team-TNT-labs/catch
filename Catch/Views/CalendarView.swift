import SwiftUI

/// 날짜별 스티커 달력 — 한 칸에 그날 찍은 스티커가 겹쳐 쌓이고(최신이 맨 위), 누르면 펼쳐진다.
struct CalendarView: View {
    @ObservedObject private var safeArea = SafeAreaStore.shared
    @StateObject private var model = CalendarModel()
    @State private var openDay: Date?

    private let cal = Calendar.current

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 10) {
                header
                weekdays
                grid
                Spacer(minLength: 0)
            }
            .padding(.top, deviceSafeAreaTop + 6)
            .padding(.leading, 16 + deviceSafeAreaLeading)
            .padding(.trailing, 16 + deviceSafeAreaTrailing)
            .padding(.bottom, deviceBottomBarInset + SetlogBottomBar.pillHeight + 8)

            if let day = openDay {
                DaySpreadView(day: day, catches: model.catches(on: day)) {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) { openDay = nil }
                }
                .transition(.opacity)
            }
        }
        .task { await model.load() }
    }

    // MARK: - 머리말(월 이동)

    private var header: some View {
        HStack {
            stepButton("chevron.left") { model.step(-1) }
            Spacer()
            Text(model.monthTitle)
                .font(.system(size: 20, weight: .heavy))
                .foregroundStyle(Theme.ink)
            Spacer()
            stepButton("chevron.right") { model.step(1) }
                .opacity(model.canStepForward ? 1 : 0.25)
                .disabled(!model.canStepForward)
        }
        .padding(.horizontal, 2)
    }

    private func stepButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.lime)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Theme.surface.opacity(0.7)))
        }
    }

    private var weekdays: some View {
        HStack(spacing: 0) {
            ForEach(model.weekdaySymbols, id: \.self) { s in
                Text(s)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - 달력 격자

    private var grid: some View {
        GeometryReader { g in
            let cell = (g.size.width - 6 * 4) / 7
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(model.slots, id: \.self) { slot in
                    if let day = slot.day {
                        DayCell(day: day,
                                catches: model.catches(on: day),
                                isToday: cal.isDateInToday(day),
                                side: cell)
                            .onTapGesture {
                                guard !model.catches(on: day).isEmpty else { return }
                                withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { openDay = day }
                            }
                    } else {
                        Color.clear.frame(height: cell)
                    }
                }
            }
        }
    }
}

// MARK: - 하루 칸

private struct DayCell: View {
    let day: Date
    let catches: [CloudCatch]
    let isToday: Bool
    let side: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.surface.opacity(catches.isEmpty ? 0.35 : 0.6))
                .overlay {
                    if isToday {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Theme.lime, lineWidth: 1.5)
                    }
                }

            // 겹쳐 쌓기 — 오래된 것부터 그려 최신이 맨 위로 온다.
            ZStack {
                ForEach(Array(stack.enumerated().reversed()), id: \.element.id) { i, c in
                    BorderedStickerImage(path: c.bodyPath ?? c.imagePath)
                        .frame(width: side * 0.72, height: side * 0.72)
                        .rotationEffect(.degrees(Double(i) * -11 + 6))
                        .offset(x: CGFloat(i) * -3.5, y: CGFloat(i) * -3)
                        .shadow(color: .black.opacity(0.45), radius: 1.5, y: 1)
                }
            }
            .padding(2)

            if catches.count > 1 {
                Text("\(catches.count)")
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(Capsule().fill(Theme.lime))
                    .offset(x: side * 0.28, y: side * 0.3)
            }

            Text("\(Calendar.current.component(.day, from: day))")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(catches.isEmpty ? Theme.muted : Theme.ink.opacity(0.9))
                .shadow(color: .black.opacity(0.6), radius: 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(4)
        }
        .frame(height: side)
    }

    /// 겹쳐 보여줄 최대 장수(최신 순).
    private var stack: [CloudCatch] { Array(catches.prefix(3)) }
}

// MARK: - 눌렀을 때 펼쳐지는 화면

private struct DaySpreadView: View {
    let day: Date
    let catches: [CloudCatch]
    var onClose: () -> Void

    @State private var spread = false

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onClose() }

            VStack(spacing: 14) {
                Text(title)
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(Theme.ink)
                    .opacity(spread ? 1 : 0)

                // 적을 땐 화면 가운데에 모아 보여주고, 많을 때만 스크롤로 넘긴다.
                if catches.count <= 9 {
                    spreadGrid
                } else {
                    ScrollView { spreadGrid }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                }
            }
            .padding(.horizontal, 24 + deviceSafeAreaLeading)
            .padding(.top, deviceSafeAreaTop + 12)
            .padding(.bottom, deviceBottomBarInset + SetlogBottomBar.pillHeight + 12)
        }
        .onAppear { spread = true }
    }

    private var spreadGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            ForEach(Array(catches.enumerated()), id: \.element.id) { i, c in
                BorderedStickerImage(path: c.bodyPath ?? c.imagePath)
                    .frame(height: 96)
                    .scaleEffect(spread ? 1 : 0.4)
                    .opacity(spread ? 1 : 0)
                    .animation(.spring(response: 0.42, dampingFraction: 0.76)
                        .delay(Double(i) * 0.035), value: spread)
            }
        }
        .padding(.horizontal, 4)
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

    var canStepForward: Bool {
        !cal.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    var monthTitle: String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("yMMMM")
        return f.string(from: month)
    }

    /// 로케일 기준 요일 머리글(일요일 시작 등 지역 설정을 따른다).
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
