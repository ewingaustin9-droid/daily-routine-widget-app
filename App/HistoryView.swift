import DailyCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ink) private var ink
    @State private var history: History?
    @State private var failure: String?
    @State private var month = 0
    @State private var selected: Day?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let history {
                    VStack(alignment: .leading, spacing: 26) {
                        calendar(history)
                        if let selected { detail(history, selected) }
                        summary(history)
                        weeks(history)
                        tasks(history)
                    }
                    .padding(20)
                } else if let failure {
                    Text(failure).foregroundStyle(ink.secondary).padding(20)
                }
            }
            .panel(ink)
            .navigationTitle("History").navigationBarTitleDisplayMode(.inline)
        }
        .onAppear(perform: load)
        .onChange(of: model.revision) { load() }
    }

    private func load() {
        do {
            let past = try SharedStore.open().records(from: Day(1, 1, 1))
            history = History(past: past, agenda: model.state.agenda(), today: model.state.today)
            failure = nil
        } catch { failure = error.localizedDescription }
    }

    // MARK: Calendar

    private func calendar(_ history: History) -> some View {
        let first = firstOfMonth
        let next = Self.month(first, plus: 1)
        let firstWeekday = Calendar.current.firstWeekday
        let blanks = (first.weekday - firstWeekday + 7) % 7
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        return VStack(spacing: 10) {
            HStack {
                Text(Format.month(first).uppercased()).font(.system(.subheadline, weight: .bold)).tracking(1.6)
                Spacer()
                Button { month -= 1 } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("Previous month")
                Button { month += 1 } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.disabled(month >= 0).accessibilityLabel("Next month")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                // Negative ids keep the cells of all three groups distinct within one grid.
                ForEach(-7..<0, id: \.self) { MicroLabel(symbols[(firstWeekday + 6 + $0) % 7]).accessibilityHidden(true) }
                ForEach(-20..<(-20 + blanks), id: \.self) { _ in Color.clear.accessibilityHidden(true) }
                ForEach(first.ordinal..<next.ordinal, id: \.self) { cell(history, Day(ordinal: $0)) }
            }
        }
    }

    /// A day fills from the bottom as it is completed, like a level gauge.
    private func cell(_ history: History, _ day: Day) -> some View {
        let summary = history.days[day]
        return Button { selected = selected == day ? nil : day } label: {
            VStack(spacing: 5) {
                Text("\(day.ymd.day)").font(.system(.footnote, design: .monospaced, weight: day == history.today ? .bold : .regular))
                    .foregroundStyle(day == history.today ? ink.accent : summary == nil ? ink.secondary.opacity(0.6) : ink.text)
                ProgressGauge(done: summary?.done ?? 0, total: summary?.total ?? 0, style: .segments, cells: 4, lit: ink.text,
                              unlit: summary == nil ? .clear : ink.divider)
                    .frame(width: 26, height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(selected == day ? ink.surface : .clear, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(summary == nil)
        .accessibilityLabel(Format.date(day, .dayMonth))
        .accessibilityValue(summary.map { "\($0.done) of \($0.total) done" } ?? "No records")
    }

    private var firstOfMonth: Day {
        let c = model.state.today.ymd
        return Self.month(Day(c.year, c.month, 1), plus: month)
    }

    private static func month(_ first: Day, plus count: Int) -> Day {
        let c = first.ymd
        let index = c.year * 12 + c.month - 1 + count
        return Day(index / 12, index % 12 + 1, 1)
    }

    private func detail(_ history: History, _ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            MicroLabel("\(Format.weekday(day)) \(Format.date(day, model.settings.dateStyle))")
            ForEach(history.records(on: day)) { record in
                HStack(spacing: 12) {
                    Checkbox(isOn: record.status == .done, style: model.settings.checkbox, ink: ink)
                    Text(record.minute.map { Format.time($0, model.settings.timeStyle) } ?? "--:--")
                        .font(.system(.footnote, design: .monospaced)).foregroundStyle(ink.secondary)
                    Text(record.title).font(.subheadline)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(record.status == .done ? "Done" : "Not done")
            }
        }
    }

    // MARK: Statistics

    private func summary(_ history: History) -> some View {
        let recent = (1...30).compactMap { history.days[history.today - $0]?.fraction }
        return HStack(alignment: .top, spacing: 32) {
            reading("Today", history.days[history.today].map { percent($0.fraction) } ?? "–")
            reading("30-day average", recent.isEmpty ? "–" : percent(recent.reduce(0, +) / Double(recent.count)))
            if model.settings.showsStreak { reading("Streak", "\(history.streak(goal: model.settings.streakGoal)) d") }
        }
    }

    private func reading(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(.title2, design: .monospaced, weight: .semibold))
            MicroLabel(label)
        }
        .accessibilityElement(children: .combine)
    }

    private func weeks(_ history: History) -> some View {
        let weeks = history.weeklyAverages(count: 8, firstWeekday: Calendar.current.firstWeekday)
        return VStack(alignment: .leading, spacing: 10) {
            MicroLabel("Weekly average")
            ForEach(weeks, id: \.start) { week in
                bar("\(Format.date(week.start, model.settings.dateStyle))", week.average, labelWidth: 84)
            }
        }
    }

    @ViewBuilder
    private func tasks(_ history: History) -> some View {
        let tasks = history.consistency(window: 30)
        VStack(alignment: .leading, spacing: 10) {
            MicroLabel("Task consistency, last 30 days")
            if tasks.isEmpty { Text("Appears after your first full day.").font(.subheadline).foregroundStyle(ink.secondary) }
            ForEach(tasks) { bar($0.title, $0.fraction, labelWidth: 150) }
        }
    }

    private func bar(_ label: String, _ fraction: Double?, labelWidth: Double) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.footnote).lineLimit(1).frame(width: labelWidth, alignment: .leading)
            ProgressGauge(done: Int((fraction ?? 0) * 1000), total: 1000, style: model.settings.progress, cells: 20, lit: ink.text, unlit: ink.divider)
                .frame(height: 6)
            Text(fraction.map(percent) ?? "–").font(.system(.footnote, design: .monospaced)).foregroundStyle(ink.secondary).frame(width: 44, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func percent(_ fraction: Double) -> String { "\(Int(fraction * 100))%" }
}
