import SwiftUI

/// 날짜별 스티커 달력 — 하루가 한 줄이고, 그날 찍은 스티커가 한 자리에 겹쳐 쌓인다(최신이 맨 위).
/// 줄을 누르면 그날 것들이 펼쳐진다.
struct CalendarView: View {
    @ObservedObject private var safeArea = SafeAreaStore.shared
    @StateObject private var model = CalendarModel()
    @State private var openDay: Date?

    private let cal = Calendar.current

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.months, id: \.self) { month in
                        Section {
                            ForEach(model.days(in: month), id: \.self) { day in
                                DayRow(day: day,
                                       catches: model.catches(on: day),
                                       isToday: cal.isDateInToday(day))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        guard !model.catches(on: day).isEmpty else { return }
                                        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                                            openDay = day
                                        }
                                    }
                            }
                        } header: {
                            monthHeader(month)
                        }
                    }
                }
                .padding(.leading, 16 + deviceSafeAreaLeading)
                .padding(.trailing, 16 + deviceSafeAreaTrailing)
                .padding(.bottom, deviceBottomBarInset + SetlogBottomBar.pillHeight + 16)
            }
            .scrollIndicators(.hidden)
            .safeAreaPadding(.top, deviceSafeAreaTop + 4)
            // 스크롤한 내용이 상태바 밑으로 그대로 지나가면 지저분하다 — 위쪽을 배경색으로 덮는다.
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black, .black, .black.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: deviceSafeAreaTop + 16)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            if model.isEmpty {
                Text("아직 모은 스티커가 없어요")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.muted)
            }

            if let day = openDay {
                DaySpreadView(day: day, catches: model.catches(on: day)) {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { openDay = nil }
                }
                .transition(.opacity)
            }
        }
        .task { await model.load() }
    }

    private func monthHeader(_ month: Date) -> some View {
        Text(model.monthTitle(month))
            .font(.system(size: 13, weight: .heavy))
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .background(Theme.background)
    }
}

// MARK: - 하루 한 줄

private struct DayRow: View {
    let day: Date
    let catches: [CloudCatch]
    let isToday: Bool

    /// 쌓인 더미가 차지하는 자리.
    private let pile: CGFloat = 132

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(spacing: 2) {
                Text("\(Calendar.current.component(.day, from: day))")
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .foregroundStyle(isToday ? .black : Theme.ink)
                    .frame(width: 42, height: 42)
                    .background {
                        if isToday { Circle().fill(Theme.lime) }
                    }
                Text(weekday)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.muted)
            }
            .frame(width: 46)

            if catches.isEmpty {
                emptySlot
            } else {
                StickerPile(catches: catches, side: pile * 0.62)
                    .frame(height: pile)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 6)
    }

    private var emptySlot: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
            .foregroundStyle(Theme.muted.opacity(0.35))
            .frame(height: pile * 0.52)
            .frame(maxWidth: .infinity)
            .overlay {
                Text(isToday ? "오늘은 아직" : " ")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.muted.opacity(0.8))
            }
    }

    private var weekday: String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("EEE")
        return f.string(from: day)
    }
}

// MARK: - 겹쳐 쌓인 더미

/// 한 자리에 겹쳐 쌓인 스티커. 최신이 맨 위, 아래로 갈수록 살짝 돌아가며 작아진다.
private struct StickerPile: View {
    let catches: [CloudCatch]
    /// 기준 한 변 — 비율이 달라도 '보이는 넓이'를 이 값의 제곱으로 맞춘다.
    let side: CGFloat

    private var shown: [CloudCatch] { Array(catches.prefix(4)) }

    var body: some View {
        ZStack {
            // 오래된 것부터 그려야 최신이 맨 위로 온다.
            ForEach(Array(shown.enumerated()).reversed(), id: \.element.id) { i, c in
                EqualAreaSticker(path: c.bodyPath ?? c.imagePath, side: side * depth(i))
                    .rotationEffect(.degrees(angle(i)))
                    .offset(x: CGFloat(i) * 7, y: CGFloat(i) * 5)
                    .shadow(color: .black.opacity(0.5), radius: 5, x: 0, y: 3)
                    .zIndex(Double(shown.count - i))
            }

            if catches.count > shown.count {
                Text("+\(catches.count - shown.count)")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Theme.lime))
                    .offset(x: side * 0.62, y: side * 0.5)
            }
        }
    }

    /// 아래 장일수록 조금씩 작게 — 깊이감.
    private func depth(_ i: Int) -> CGFloat { 1 - CGFloat(i) * 0.07 }

    /// 더미처럼 보이도록 좌우로 번갈아 기울인다(항상 같은 값이라 다시 그려도 안 흔들린다).
    private func angle(_ i: Int) -> Double {
        let steps: [Double] = [-5, 7, -12, 14]
        return steps[i % steps.count]
    }
}

/// 비율이 제각각인 스티커를 보이는 넓이가 서로 비슷하도록 맞춰 그린다.
/// 가로로 긴 스티커가 작아 보이고 세로로 긴 스티커만 커 보이는 문제를 없앤다.
private struct EqualAreaSticker: View {
    let path: String
    let side: CGFloat

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                let s = image.size
                let k = side / max(1, sqrt(s.width * s.height))
                // 극단적으로 길쭉한 스티커는 한 변을 제한해 줄을 넘지 않게.
                let w = min(s.width * k, side * 1.5)
                let h = min(s.height * k, side * 1.5)
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(width: w, height: h)
            } else {
                Color.clear.frame(width: side, height: side)
            }
        }
        .task(id: path) { image = await BorderedSticker.image(path: path) }
    }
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
                EqualAreaSticker(path: c.bodyPath ?? c.imagePath, side: columns == 1 ? 220 : 130)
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
    /// 보여줄 날짜 — 스티커가 있는 날 + 오늘, 최신순.
    @Published private(set) var allDays: [Date] = []

    private let cal = Calendar.current
    private let repo = CatchRepository.shared

    var isEmpty: Bool { byDay.isEmpty }

    func load() async {
        var map: [Date: [CloudCatch]] = [:]
        for c in repo.localCatches() {
            guard repo.hasLocalImage(c), let d = repo.caughtDate(for: c) else { continue }
            map[cal.startOfDay(for: d), default: []].append(c)
        }
        for (k, v) in map {
            map[k] = v.sorted { (repo.caughtDate(for: $0) ?? .distantPast) > (repo.caughtDate(for: $1) ?? .distantPast) }
        }
        byDay = map

        var days = Set(map.keys)
        days.insert(cal.startOfDay(for: Date()))   // 오늘은 비어 있어도 자리를 둔다
        allDays = days.sorted(by: >)
    }

    func catches(on day: Date) -> [CloudCatch] { byDay[cal.startOfDay(for: day)] ?? [] }

    /// 날짜가 있는 달들(최신순).
    var months: [Date] {
        var seen: [Date] = []
        for d in allDays {
            guard let m = cal.date(from: cal.dateComponents([.year, .month], from: d)) else { continue }
            if seen.last != m { seen.append(m) }
        }
        return seen
    }

    func days(in month: Date) -> [Date] {
        allDays.filter { cal.isDate($0, equalTo: month, toGranularity: .month) }
    }

    func monthTitle(_ month: Date) -> String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("yMMMM")
        return f.string(from: month)
    }
}
