import DailyCore
import SwiftUI

struct TodayView: View {
    @Binding var editing: EditorTarget?
    @Environment(AppModel.self) private var model
    @Environment(\.ink) private var ink
    @State private var entry = ""
    @State private var repeats = true
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                list(now: context.date).onChange(of: context.date) { _, date in model.tick(date) }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { quickAdd }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func list(now: Date) -> some View {
        let agenda = model.state.agenda()
        let board = Board(agenda: agenda, now: now, clock: model.state.clock(), mode: .all, showsCompleted: true, capacity: max(agenda.count, 1))
        // `.all` with room for everything puts the whole day on one page; a finished day keeps its list here.
        let rows = board.kind == .complete ? Board(agenda: agenda, now: now, clock: model.state.clock(), mode: .all, showsCompleted: true,
                                                   capacity: max(agenda.count, 1), offset: -1).rows : board.rows
        let skipped = agenda.filter { $0.status == .skipped }
        return List {
            header(board).listRowSeparator(.hidden).listRowBackground(ink.background)
            ForEach(rows) { row in
                TodayRow(row: row, edit: { editing = EditorTarget(task: row.item.task, isNew: false) })
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                    .listRowBackground(ink.background)
                    .listRowSeparatorTint(ink.divider)
                    .swipeActions(edge: .trailing) {
                        Button("Skip today") { model.set(.skipped, row.item) }.tint(ink.secondary)
                        Button("Edit") { editing = EditorTarget(task: row.item.task, isNew: false) }.tint(ink.completed)
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button(row.item.isDone ? "Undo" : "Done") { model.set(row.item.isDone ? .open : .done, row.item) }.tint(ink.accent)
                    }
            }
            if rows.isEmpty {
                Text("Nothing scheduled today. Add a task below, or review your routines.")
                    .foregroundStyle(ink.secondary).listRowBackground(ink.background).listRowSeparator(.hidden)
            }
            if !skipped.isEmpty {
                Section {
                    ForEach(skipped) { item in
                        HStack {
                            Text(item.task.name).foregroundStyle(ink.secondary)
                            Spacer()
                            Button("Restore") { model.set(.open, item) }.buttonStyle(.borderless)
                        }
                        .listRowBackground(ink.background).listRowSeparatorTint(ink.divider)
                    }
                } header: { MicroLabel("Skipped today") }
            }
        }
        .listStyle(.plain)
        .panel(ink)
        .animation(.easeOut(duration: 0.18), value: agenda)
        .refreshable { await MainActor.run { model.reload() } }
    }

    private func header(_ board: Board) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Format.weekday(model.state.today).uppercased())
                        .font(model.settings.font.font(.title2, .bold)).tracking(2)
                    MicroLabel("\(Format.date(model.state.today, model.settings.dateStyle))  \(model.state.title())")
                }
                Spacer()
                Text("\(board.done)\(Text("/\(board.total)").foregroundStyle(ink.secondary))")
                    .font(.system(.title, design: .monospaced, weight: .semibold))
                    .contentTransition(.numericText())
                    .accessibilityLabel("\(board.done) of \(board.total) done")
            }
            HStack(spacing: 10) {
                ProgressGauge(done: board.done, total: board.total, style: model.settings.progress, cells: 30, lit: ink.accent, unlit: ink.divider)
                    .frame(height: 8)
                Text(board.kind == .complete ? "DAY COMPLETE" : "\(board.percent)%")
                    .font(.system(.caption, design: .monospaced)).foregroundStyle(ink.secondary)
            }
        }
        .padding(.vertical, 10)
    }

    private var quickAdd: some View {
        HStack(spacing: 12) {
            TextField("", text: $entry, prompt: Text("Add: 16:00 Cardio").foregroundStyle(ink.secondary))
                .focused($isTyping)
                .submitLabel(.done)
                .onSubmit(add)
                .accessibilityLabel("Quick add. Start with a time to schedule it.")
            if isTyping {
                Button(repeats ? "DAILY" : "TODAY") { repeats.toggle() }
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .frame(minWidth: 52, minHeight: 44)
                    .accessibilityLabel(repeats ? "Repeats every day" : "Only today")
                    .accessibilityHint("Switches between every day and only today")
            }
            Button { isTyping || !entry.isEmpty ? add() : (editing = model.newTask()) } label: {
                Image(systemName: isTyping ? "return" : "plus").fontWeight(.semibold).frame(width: 44, height: 44)
            }
            .accessibilityLabel(isTyping ? "Add task" : "New task with details")
        }
        .buttonStyle(.borderless)
        .padding(.leading, 20).padding(.trailing, 8)
        .frame(minHeight: 52)
        .foregroundStyle(ink.text)
        .background(ink.surface)
        .overlay(alignment: .top) { ink.divider.frame(height: 1) }
    }

    private func add() {
        let parsed = QuickEntry.parse(entry)
        guard !parsed.name.isEmpty else { isTyping = false; return }
        guard var task = model.newTask()?.task else { return }
        task.name = parsed.name
        task.minute = parsed.minute
        if !repeats { task.schedule.rule = .once }
        // The text stays in the field if saving fails.
        if model.perform({ try $0.save([task]) }) { entry = "" }
    }
}

private struct TodayRow: View {
    let row: Board.Row
    let edit: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.ink) private var ink

    var body: some View {
        let task = row.item.task, isNow = row.phase == .highlighted
        HStack(spacing: 0) {
            Button { model.set(row.item.isDone ? .open : .done, row.item) } label: {
                HStack(spacing: 14) {
                    Checkbox(isOn: row.item.isDone, isHighlighted: isNow, style: model.settings.checkbox, ink: ink, size: 22)
                    Text(task.minute.map { Format.time($0, model.settings.timeStyle) } ?? "--:--")
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundStyle(row.item.isDone ? ink.completed : isNow ? ink.accent : ink.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.name)
                            .font(model.settings.font.font(.body, isNow ? .semibold : .regular))
                            .strikethrough(row.item.isDone, color: ink.completed)
                            .foregroundStyle(row.item.isDone ? ink.completed : ink.text)
                        if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(ink.secondary) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 8)
                .frame(minHeight: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([task.name, task.minute.map { Format.time($0, model.settings.timeStyle) }, detail].compactMap { $0 }.joined(separator: ", "))
            .accessibilityValue(row.item.isDone ? "Done" : isNow ? "Not done, up now" : "Not done")
            .accessibilityHint(row.item.isDone ? "Marks as not done" : "Marks as done")
            Button(action: edit) {
                Image(systemName: task.symbol ?? "chevron.right").font(.footnote)
                    .foregroundStyle(task.accent.map { Color(hex: $0) } ?? ink.secondary)
                    .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(task.name)")
        }
        .overlay(alignment: .leading) {
            if isNow { ink.accent.frame(width: 3, height: 22).offset(x: -12) }
        }
    }

    private var detail: String {
        [row.phase == .overdue ? "Late" : nil, row.item.task.duration.map { "\($0) min" },
         row.item.task.priority == .high ? "Important" : nil, row.item.task.notes.isEmpty ? nil : row.item.task.notes]
            .compactMap { $0 }.joined(separator: " · ")
    }
}
