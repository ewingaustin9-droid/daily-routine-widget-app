import DailyCore
import SwiftUI

struct TaskEditor: View {
    let target: EditorTarget
    @State private var task: RoutineTask
    @State private var confirmingDelete = false
    @Environment(AppModel.self) private var model
    @Environment(\.ink) private var ink
    @Environment(\.dismiss) private var dismiss

    init(target: EditorTarget) {
        self.target = target
        _task = State(initialValue: target.task)
    }

    private var name: String { task.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    basics
                    schedule
                    details
                    if !target.isNew { management }
                }
                .listRowBackground(ink.surface)
            }
            .panel(ink)
            .navigationTitle(target.isNew ? "New task" : "Edit task").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(name.isEmpty) }
            }
        }
        .interactiveDismissDisabled(task != target.task)
    }

    private var basics: some View {
        Section {
            TextField("Name", text: $task.name).submitLabel(.done)
            Toggle("Scheduled time", isOn: Binding(get: { task.minute != nil }, set: { isOn in
                task.minute = isOn ? defaultMinute : nil
                if !isOn { task.reminder = nil }
            }))
            if let minute = task.minute {
                DatePicker("Time", selection: Binding(get: { Self.clock.instant(Self.anyDay, minute: minute) }, set: {
                    let c = Self.clock.calendar.dateComponents([.hour, .minute], from: $0)
                    task.minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                }), displayedComponents: .hourAndMinute)
                .environment(\.timeZone, Self.clock.calendar.timeZone)
                Picker("Reminder", selection: $task.reminder) {
                    Text("None").tag(Int?.none)
                    Text("At the time").tag(Int?.some(0))
                    ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) min before").tag(Int?.some($0)) }
                }
                if task.reminder != nil, !model.settings.remindersEnabled {
                    Text("Reminders are off. Turn them on in Customize.").font(.footnote).foregroundStyle(ink.secondary)
                }
            }
            Picker("Duration", selection: $task.duration) {
                Text("None").tag(Int?.none)
                ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240], id: \.self) { Text("\($0) min").tag(Int?.some($0)) }
            }
        } header: { MicroLabel("Task") }
    }

    /// UTC has no daylight saving gaps, so every time of day can be picked.
    private static let clock = DayClock(timeZone: TimeZone(secondsFromGMT: 0) ?? .current)
    private static let anyDay = Day(2026, 1, 1)
    private var defaultMinute: Int {
        let hour = Calendar.current.component(.hour, from: .now)
        return (hour + 1) % 24 * 60
    }

    // MARK: Schedule

    private enum Repeat: String, CaseIterable { case everyDay = "Every day", weekdays = "Weekdays", weekends = "Weekends", specific = "Specific days", interval = "Every few days", once = "Once" }
    /// Remembers that the user chose "Specific days" even while the days happen to equal a preset.
    @State private var prefersSpecific = false

    private var repeatChoice: Repeat {
        switch task.schedule.rule {
        case .once: .once
        case .everyDays: .interval
        case .weekdays(let days):
            prefersSpecific ? .specific : days.count == 7 ? .everyDay : days == Set(2...6) ? .weekdays : days == [1, 7] ? .weekends : .specific
        }
    }

    private var schedule: some View {
        Section {
            Picker("Repeats", selection: Binding(get: { repeatChoice }, set: { choice in
                prefersSpecific = choice == .specific
                switch choice {
                case .everyDay: task.schedule.rule = .everyDay
                case .weekdays: task.schedule.rule = .workdays
                case .weekends: task.schedule.rule = .weekend
                case .specific: if case .weekdays = task.schedule.rule {} else { task.schedule.rule = .weekdays([model.state.today.weekday]) }
                case .interval: task.schedule.rule = .everyDays(2)
                case .once:
                    task.schedule.rule = .once
                    task.schedule.end = nil
                    if task.schedule.start < model.state.today { task.schedule.start = model.state.today }
                }
            })) { ForEach(Repeat.allCases, id: \.self) { Text($0.rawValue) } }

            if case .weekdays(let days) = task.schedule.rule, repeatChoice == .specific {
                WeekdayPicker(days: Binding(get: { days }, set: { task.schedule.rule = .weekdays($0) }))
                if days.isEmpty { Text("Choose at least one day.").font(.footnote).foregroundStyle(ink.accent) }
            }
            if case .everyDays(let n) = task.schedule.rule {
                Stepper("Every \(n) days", value: Binding(get: { n }, set: { task.schedule.rule = .everyDays($0) }), in: 2...365)
            }
            DatePicker(task.schedule.rule == .once ? "Date" : "Starts", selection: $task.schedule.start.date, displayedComponents: .date)
            if task.schedule.rule != .once {
                Toggle("End date", isOn: Binding(get: { task.schedule.end != nil }, set: { task.schedule.end = $0 ? max(task.schedule.start, model.state.today) + 30 : nil }))
                if let end = task.schedule.end {
                    DatePicker("Ends", selection: Binding(get: { end }, set: { task.schedule.end = max($0, task.schedule.start) }).date,
                               displayedComponents: .date)
                }
            }
            Picker("Routine", selection: $task.routineID) {
                ForEach(model.state.routines) { Text($0.name).tag($0.id) }
            }
        } header: { MicroLabel("Schedule") }
    }

    // MARK: Details

    private static let symbols = [
        "sunrise", "sun.max", "moon", "bed.double", "drop", "shower", "pills", "cross.case", "heart", "brain.head.profile",
        "dumbbell", "figure.run", "figure.walk", "bicycle", "fork.knife", "cup.and.saucer", "cart", "book", "book.closed", "pencil",
        "character.bubble", "graduationcap", "laptopcomputer", "briefcase", "envelope", "phone", "iphone.slash", "checklist", "calendar", "clock",
        "house", "washer", "trash", "leaf", "pawprint", "car", "creditcard", "music.note", "paintbrush", "person.2",
    ]

    private var details: some View {
        Section {
            TextField("Category", text: $task.category)
            let used = Set(model.state.tasks.map(\.category)).subtracting(["", task.category]).sorted()
            if !used.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(used, id: \.self) { name in
                            Button(name) { task.category = name }.buttonStyle(.borderless).font(.footnote).frame(minHeight: 32)
                        }
                    }
                }
            }
            TextField("Notes", text: $task.notes, axis: .vertical).lineLimit(1...5)
            Picker("Priority", selection: $task.priority) {
                Text("Low").tag(Priority.low)
                Text("Normal").tag(Priority.normal)
                Text("High").tag(Priority.high)
            }
            Toggle("Own colour", isOn: Binding(get: { task.accent != nil }, set: { task.accent = $0 ? model.settings.palette(dark: true).accent : nil }))
            if let accent = task.accent {
                ColorPicker("Colour", selection: Binding(get: { Color(hex: accent) }, set: { task.accent = $0.hex ?? accent }), supportsOpacity: false)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                symbolButton(nil)
                ForEach(Self.symbols, id: \.self) { symbolButton($0) }
            }
            .padding(.vertical, 4)
        } header: { MicroLabel("Details") } footer: {
            Text("High-priority tasks are shown first when several are late.").foregroundStyle(ink.secondary)
        }
    }

    private func symbolButton(_ symbol: String?) -> some View {
        let isSelected = task.symbol == symbol
        return Button { task.symbol = symbol } label: {
            Image(systemName: symbol ?? "circle.slash")
                .foregroundStyle(isSelected ? ink.background : ink.secondary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isSelected ? ink.text : .clear, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol.map { $0.replacingOccurrences(of: ".", with: " ") } ?? "No symbol")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var management: some View {
        Section {
            Toggle("Active", isOn: $task.isActive)
            if !task.isActive {
                Toggle("Resume automatically", isOn: Binding(get: { task.resumesOn != nil }, set: { task.resumesOn = $0 ? model.state.today + 7 : nil }))
                if let resume = task.resumesOn {
                    DatePicker("Resumes", selection: Binding(get: { resume }, set: { task.resumesOn = $0 }).date, displayedComponents: .date)
                }
            }
            Button("Duplicate") { model.duplicate(target.task); dismiss() }
            Button("Archive") {
                var archived = target.task
                archived.isArchived = true
                if model.perform({ try $0.save([archived]) }) { dismiss() }
            }
            Button("Delete", role: .destructive) { confirmingDelete = true }
                .confirmationDialog("Delete this task?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("Delete task", role: .destructive) { if model.perform({ try $0.delete(taskID: task.id) }) { dismiss() } }
                } message: { Text("Past completions stay in History.") }
        } header: { MicroLabel("Status") }
    }

    private func save() {
        task.name = name
        task.category = task.category.trimmingCharacters(in: .whitespacesAndNewlines)
        if let end = task.schedule.end, end < task.schedule.start { task.schedule.end = task.schedule.start }
        if model.perform({ try $0.save([task]) }) { dismiss() }
    }
}
