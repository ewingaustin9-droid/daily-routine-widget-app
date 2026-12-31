import AppIntents
import DailyCore
import SwiftUI
import WidgetKit

/// Everything needed to draw the panel at one moment. The page itself is worked out in the view,
/// where the real size and the user's text size are known.
struct BoardInput {
    var agenda: [Item]
    var title: String
    var settings: Preferences
    var clock: DayClock
    var day: Day
    var now: Date
    var offset = 0
    var scope = "preview"
    var routineID: UUID?

    init(state: AppState, routineID: UUID? = nil, mode: DisplayMode? = nil, themeID: String? = nil,
         now: Date, page: PageState? = nil, scope: String = "preview") {
        settings = state.settings
        if let mode { settings.mode = mode }
        if let themeID {
            settings.themeID = themeID
            settings.followsSystem = false
        }
        clock = state.clock()
        day = clock.day(at: now)
        agenda = state.agenda(for: routineID, on: day)
        title = state.title(for: routineID, on: day)
        offset = page?.offset(at: now, on: day) ?? 0
        self.now = now
        self.scope = scope
        self.routineID = routineID
    }
}

/// The instrument panel. Drawn by both the widget and the live preview in the app.
struct BoardView: View {
    let input: BoardInput

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    @ScaledMetric(relativeTo: .body) private var systemScale = 1.0

    private var settings: Preferences { input.settings }
    private var ink: Ink {
        renderingMode == .fullColor ? Ink(settings.palette(dark: colorScheme == .dark)) : .flattened
    }
    /// Follows Dynamic Type, within what a fixed-size widget can hold.
    private var scale: Double { min(max(systemScale, 0.9), 1.6) }
    private var rowHeight: Double {
        max(settings.density.minimumRow, settings.textSize.points * 1.8) * max(scale, 1)
    }
    private static let footerHeight = 28.0

    var body: some View {
        VStack(spacing: 0) {
            Link(destination: DeepLink.today.url) { header }
            rule.padding(.top, 8)
            GeometryReader { box in
                let rows = max(1, Int((box.size.height - Self.footerHeight) / rowHeight))
                let board = Board(agenda: input.agenda, now: input.now, clock: input.clock, mode: settings.mode,
                                  showsCompleted: settings.showsCompleted, capacity: rows, offset: input.offset)
                VStack(spacing: 0) {
                    switch board.kind {
                    case .tasks: taskRows(board, height: (box.size.height - Self.footerHeight) / Double(rows))
                    case .complete: complete(board)
                    case .empty: empty
                    }
                    Spacer(minLength: 0)
                    footer(board).frame(height: Self.footerHeight, alignment: .bottom)
                }
            }
        }
    }

    private var rule: some View { ink.divider.frame(height: 1) }

    private func text(_ size: Double, _ weight: Font.Weight = .regular) -> Font {
        settings.font.font(size * scale, weight)
    }

    private func digits(_ size: Double, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size * scale, weight: weight, design: .monospaced)
    }

    // MARK: Header

    private var header: some View {
        let counted = input.agenda.filter { $0.status != .skipped }
        let done = counted.filter(\.isDone).count
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(Format.weekday(input.day).uppercased())
                        .font(text(13, .bold)).tracking(1.4).foregroundStyle(ink.text)
                    Text(Format.date(input.day, settings.dateStyle).uppercased())
                        .font(digits(11)).foregroundStyle(ink.secondary)
                }
                Text(input.title.uppercased())
                    .font(text(9.5, .medium)).tracking(1.1).foregroundStyle(ink.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(done)\(Text("/\(counted.count)").foregroundStyle(ink.secondary))")
                    .font(digits(17, .semibold)).foregroundStyle(ink.text)
                    .contentTransition(.numericText())
                    .invalidatableContent()
                    .lineLimit(1)
                ProgressGauge(done: done, total: counted.count, style: .segments, cells: 8, lit: ink.text, unlit: ink.divider)
                    .frame(width: 46, height: 4)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Format.weekday(input.day)), \(input.title)")
        .accessibilityValue("\(done) of \(counted.count) done")
        .accessibilityHint("Opens the full routine")
    }

    // MARK: Rows

    private func taskRows(_ board: Board, height: Double) -> some View {
        ForEach(board.rows) { row in
            HStack(spacing: 0) {
                Toggle(isOn: row.item.isDone, intent: SetTaskDoneIntent(item: row.item)) { EmptyView() }
                    .toggleStyle(RowToggleStyle { isOn in rowLabel(row, isOn: isOn) })
                    .accessibilityLabel(spoken(row))
                Link(destination: DeepLink.task(row.id).url) { tag(row) }
                    .accessibilityLabel("Edit \(row.item.task.name)")
            }
            .frame(height: height)
            .overlay(alignment: .leading) {
                if row.phase == .highlighted {
                    ink.accent.frame(width: 2.5, height: 15 * scale).offset(x: -8).widgetAccentable()
                }
            }
            .overlay(alignment: .bottom) {
                if row.id != board.rows.last?.id { ink.divider.opacity(0.6).frame(height: 0.5) }
            }
        }
    }

    private func rowLabel(_ row: Board.Row, isOn: Bool) -> some View {
        let isNow = row.phase == .highlighted && !isOn
        return HStack(spacing: 10) {
            Checkbox(isOn: isOn, isHighlighted: isNow, style: settings.checkbox, ink: ink, size: 16 * min(scale, 1.3))
                .widgetAccentable(isNow)
            if settings.showsTimes {
                Text(row.item.task.minute.map { Format.time($0, settings.timeStyle) } ?? "--:--")
                    .font(digits(12))
                    .foregroundStyle(isOn ? ink.completed : isNow ? ink.accent : ink.secondary)
                    .frame(width: (Format.uses24Hour(settings.timeStyle) ? 38 : 60) * scale, alignment: .leading)
                    .widgetAccentable(isNow)
            }
            Text(row.item.task.name)
                .font(text(settings.textSize.points, isNow ? .semibold : .regular))
                .strikethrough(isOn, color: ink.completed)
                .foregroundStyle(isOn ? ink.completed : ink.text)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    /// The trailing slot: a quiet LATE mark, else the category. Always the way into the editor.
    @ViewBuilder
    private func tag(_ row: Board.Row) -> some View {
        let task = row.item.task
        Group {
            if row.phase == .overdue {
                Text("LATE").font(text(8.5, .semibold)).tracking(0.8)
            } else if settings.showsCategories, let symbol = task.symbol {
                Image(systemName: symbol).font(.system(size: 11 * scale))
            } else if settings.showsCategories, !task.category.isEmpty {
                Text(task.category.prefix(3).uppercased()).font(text(8.5, .semibold)).tracking(0.8)
            } else {
                Image(systemName: "chevron.right").font(.system(size: 8 * scale, weight: .semibold)).opacity(0.7)
            }
        }
        .lineLimit(1)
        .foregroundStyle(row.item.isDone ? ink.completed : task.accent.map { ink.isFlattened ? ink.secondary : Color(hex: $0) } ?? ink.secondary)
        .frame(width: 38 * min(scale, 1.2), alignment: .trailing)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private func spoken(_ row: Board.Row) -> String {
        let task = row.item.task
        return [task.name, task.minute.map { Format.time($0, settings.timeStyle) },
                task.category.isEmpty ? nil : task.category,
                row.phase == .overdue ? "overdue" : row.phase == .highlighted ? "up now" : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }

    // MARK: Whole-panel states

    private func complete(_ board: Board) -> some View {
        VStack(spacing: 14) {
            Text("DAY COMPLETE").font(text(20, .bold)).tracking(4).foregroundStyle(ink.text)
            ProgressGauge(done: 1, total: 1, style: settings.progress, cells: 24, lit: ink.accent, unlit: ink.divider)
                .frame(height: 14)
                .widgetAccentable()
            Text("\(board.done) OF \(board.total)").font(digits(12)).tracking(1.5).foregroundStyle(ink.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Day complete. All \(board.total) tasks done.")
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Text("NOTHING SCHEDULED").font(text(13, .semibold)).tracking(2).foregroundStyle(ink.text)
            Text("Use + to add a task").font(text(12)).foregroundStyle(ink.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Footer

    private func footer(_ board: Board) -> some View {
        HStack(spacing: 8) {
            ProgressGauge(done: board.done, total: board.total, style: settings.progress, cells: 20, lit: ink.accent, unlit: ink.divider)
                .frame(height: 6)
                .widgetAccentable()
            Text("\(board.percent)%")
                .font(digits(11)).foregroundStyle(ink.secondary)
                .invalidatableContent()
                .accessibilityLabel("\(board.percent) percent complete")
            HStack(spacing: 0) {
                if board.pageCount > 1 {
                    pageButton("chevron.left", "Previous tasks", board, step: -1, enabled: board.hasPrevious)
                    Text("\(board.page + 1)/\(board.pageCount)").font(digits(10)).foregroundStyle(ink.secondary)
                        .accessibilityLabel("Page \(board.page + 1) of \(board.pageCount)")
                    pageButton("chevron.right", "More tasks", board, step: 1, enabled: board.hasNext)
                }
                Link(destination: DeepLink.add(routine: input.routineID).url) { control("plus", ink.text) }
                    .accessibilityLabel("Add task")
            }
            .padding(.trailing, -8)
        }
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func pageButton(_ symbol: String, _ label: String, _ board: Board, step: Int, enabled: Bool) -> some View {
        Button(intent: ShowPageIntent(scope: input.scope, offset: board.offset + step, day: input.day)) {
            control(symbol, enabled ? ink.text : ink.divider)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func control(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 32, height: Self.footerHeight)
            .contentShape(Rectangle())
    }
}

/// Draws the row from the toggle's own state, so WidgetKit can show the check the instant it is tapped.
private struct RowToggleStyle<Row: View>: ToggleStyle {
    @ViewBuilder let row: (Bool) -> Row
    func makeBody(configuration: Configuration) -> some View { row(configuration.isOn) }
}
