import SwiftUI

/// 펼쳐 볼 날짜 — 컨테이너가 소유한다.
/// ⚠️ 전체 화면 오버레이를 페이저 자식(CalendarView) 안에서 그리면 바깥 레이아웃이 밀려
/// 하단 탭바가 화면 밖으로 내려간다. 스티커 상세·스캔과 같은 규칙으로 컨테이너에서 그린다.
@MainActor
final class DaySpreadSelection: ObservableObject {
    @Published var day: Date?
    @Published var catches: [CloudCatch] = []
    /// 그날 달력에 보일 대표 스티커.
    @Published var coverId: UUID?

    func open(_ day: Date, _ catches: [CloudCatch]) {
        self.day = day
        self.catches = catches
        coverId = CatchRepository.shared.coverId(on: day) ?? catches.first?.id
    }

    /// 펼친 화면에서 고른 스티커를 그날 대표로 삼는다.
    func pick(_ c: CloudCatch) {
        guard let day else { return }
        CatchRepository.shared.setCover(c.id, on: day)
        coverId = c.id
    }

    func close() {
        day = nil
        catches = []
        coverId = nil
    }
}

/// 날짜별 스티커 달력 — 한 달 격자에 그날 스티커가 칸보다 크게 붙는다(최신이 맨 위).
/// 칸을 누르면 그날 것들이 펼쳐진다.
struct CalendarView: View {
    @ObservedObject var selection: DaySpreadSelection
    /// 스티커가 늘거나 줄면 달력을 다시 읽는다.
    /// 페이저는 앱이 켜질 때 모든 페이지를 만들어 두므로, 처음 한 번만 읽으면 그 뒤 찍은 게 안 들어온다.
    @ObservedObject var holder: SceneHolder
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
        .task(id: holder.catches.count) { await model.load() }
        // 펼친 화면을 닫으면 그동안 바꾼 대표를 반영한다.
        .onChange(of: selection.day) { _, day in if day == nil { model.reloadCovers() } }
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
                                        cover: model.cover(on: day),
                                        total: model.catches(on: day).count,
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
    /// 그날 달력에 보여 줄 한 장.
    let cover: CloudCatch?
    /// 그날 전체 장수(배지용).
    let total: Int
    let isToday: Bool
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            EmptySlot()

            // 그날 대표 한 장. 칸 안에 담기게 두고, 긴 변도 칸을 넘지 않도록 묶는다.
            if let cover {
                EvenWidthSticker(path: cover.bodyPath ?? cover.imagePath,
                                 width: min(width, height) * 0.9,
                                 maxHeight: min(width, height))
                    .rotationEffect(.degrees(-4))
                    .shadow(color: .black.opacity(0.5), radius: 2.5, y: 1.5)
                    .frame(width: width, height: height)
            }

            // 나머지 장수는 칸 모서리에.
            if total > 1 {
                Text("+\(total - 1)")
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
        // 높이 한도를 주면 그 값까지, 없으면 폭의 1.3배까지.
        let cap = maxHeight < .greatestFiniteMagnitude ? maxHeight : width * 1.3
        if h > cap { w *= cap / h; h = cap }
        return CGSize(width: w, height: h)
    }
}

/// 상자 안에 비율 그대로 들어가되, 뷰 크기는 '줄인 실제 크기'가 된다.
/// 그래야 체크 같은 표시가 빈 공간이 아니라 스티커에 붙는다.
private struct BoxedSticker: View {
    let path: String
    let box: CGSize

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                let s = fitted(image.size)
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(width: s.width, height: s.height)
            } else {
                Color.clear.frame(width: box.width * 0.6, height: box.height * 0.6)
            }
        }
        .task(id: path) { image = await BorderedSticker.image(path: path) }
    }

    private func fitted(_ s: CGSize) -> CGSize {
        guard s.width > 0, s.height > 0 else { return box }
        let k = min(box.width / s.width, box.height / s.height)
        return CGSize(width: s.width * k, height: s.height * k)
    }
}

// MARK: - 눌렀을 때 펼쳐지는 화면

struct DaySpreadView: View {
    let day: Date
    let catches: [CloudCatch]
    /// 지금 대표로 표시 중인 스티커.
    let coverId: UUID?
    /// 탭하면 그 스티커를 그날 대표로 삼는다.
    var onPick: (CloudCatch) -> Void
    var onClose: () -> Void

    @State private var spread = false

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onClose() }

            // 모든 스티커를 '같은 크기 상자'에 맞춰 넣는다 — 세로로 긴 스티커가 화면을
            // 독차지하지 않고, 줄 높이가 고르게 유지된다.
            GeometryReader { g in
                let box = cellBox(in: g.size)
                VStack(spacing: 14) {
                    VStack(spacing: 4) {
                        Text(title)
                            .font(.system(size: 17, weight: .heavy))
                            .foregroundStyle(Theme.ink)
                        if catches.count > 1 {
                            Text("달력에 보일 스티커를 고르세요")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .opacity(spread ? 1 : 0)

                    if catches.count <= maxWithoutScroll {
                        rows(box)
                    } else {
                        ScrollView { rows(box) }
                            .scrollIndicators(.hidden)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            .padding(.horizontal, 22)
            .padding(.top, 10)
            .padding(.bottom, 14)
        }
        .onAppear { spread = true }
    }

    private var columns: Int {
        switch catches.count {
        case 1: return 1
        case 2...6: return 2
        default: return 3
        }
    }

    /// 스크롤 없이 한 화면에 담는 최대 장수.
    private var maxWithoutScroll: Int { columns * 3 }

    /// 스티커 한 장이 들어갈 상자 — 가로는 칸 폭, 세로는 그 1.15배를 넘지 않는다.
    private func cellBox(in size: CGSize) -> CGSize {
        let cols = CGFloat(columns)
        let gap: CGFloat = 14
        let rows = CGFloat(min(3, max(1, Int(ceil(Double(catches.count) / Double(columns))))))
        let w = (size.width - gap * (cols - 1)) / cols
        let h = (size.height - 54 - gap * (rows - 1)) / rows
        return CGSize(width: w, height: min(h, w * 1.4))
    }

    private func rows(_ box: CGSize) -> some View {
        let chunks = stride(from: 0, to: catches.count, by: columns).map { start in
            Array(catches[start..<min(start + columns, catches.count)])
        }
        return VStack(spacing: 14) {
            ForEach(Array(chunks.enumerated()), id: \.offset) { r, row in
                HStack(spacing: 14) {
                    ForEach(Array(row.enumerated()), id: \.element.id) { c, item in
                        cell(item, index: r * columns + c, box: box)
                    }
                    if row.count < columns {
                        ForEach(0..<(columns - row.count), id: \.self) { _ in
                            Color.clear.frame(width: box.width, height: box.height)
                        }
                    }
                }
            }
        }
    }

    /// 스티커 한 장 — 상자에 맞춰 줄인 실제 크기로 그린다(체크도 스티커에 붙는다).
    private func cell(_ c: CloudCatch, index: Int, box: CGSize) -> some View {
        let picked = c.id == coverId
        return BoxedSticker(path: c.bodyPath ?? c.imagePath, box: box)
            .overlay(alignment: .topTrailing) {
                if picked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(.black)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Theme.lime))
                }
            }
            .frame(width: box.width, height: box.height)
            .scaleEffect(spread ? 1 : 0.5)
            .opacity(spread ? 1 : 0)
            .animation(.spring(response: 0.44, dampingFraction: 0.74)
                .delay(Double(index) * 0.04), value: spread)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { onPick(c) }
            }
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
    /// 날짜별 대표 스티커 id — 고른 적 없으면 비어 있고 가장 최신을 쓴다.
    @Published private(set) var coverIds: [Date: UUID] = [:]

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
        reloadCovers()
    }

    func catches(on day: Date) -> [CloudCatch] { byDay[cal.startOfDay(for: day)] ?? [] }

    /// 그날 달력에 보여 줄 한 장 — 고른 대표, 없으면 가장 최신.
    func cover(on day: Date) -> CloudCatch? {
        let items = catches(on: day)
        if let id = coverIds[cal.startOfDay(for: day)], let picked = items.first(where: { $0.id == id }) {
            return picked
        }
        return items.first
    }

    func reloadCovers() {
        var map: [Date: UUID] = [:]
        for day in byDay.keys {
            if let id = repo.coverId(on: day) { map[day] = id }
        }
        coverIds = map
    }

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
