import DailyCore
import SwiftUI

struct RoutinesView: View {
    @Binding var editing: EditorTarget?
    @Environment(AppModel.self) private var model
    @Environment(\.ink) private var ink
    @State private var path: [UUID] = []
    @State private var deleting: Routine?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(model.state.routines) { routine in
                    NavigationLink(value: routine.id) { row(routine) }
                        .listRowBackground(ink.background).listRowSeparatorTint(ink.divider)
                        .swipeActions {
                            Button("Delete") { deleting = routine }.tint(ink.accent)
                            Button("Duplicate") { model.duplicate(routine) }.tint(ink.completed)
                        }
                        .contextMenu {
                            Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicate(routine) }
                            Button("Delete", systemImage: "trash", role: .destructive) { deleting = routine }
                        }
                }
                .onMove { from, to in
                    var ids = model.state.routines.map(\.id)
                    ids.move(fromOffsets: from, toOffset: to)
                    model.perform { try $0.reorder(routines: ids) }
                }
                if model.state.routines.isEmpty {
                    Text("No routines yet. Use + to create one.").foregroundStyle(ink.secondary)
                        .listRowBackground(ink.background).listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .panel(ink)
            .navigationTitle("Routines").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { RoutineDetail(id: $0, editing: $editing) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Every day") { create("New routine", Set(1...7)) }
                        Button("Weekdays") { create("Weekday routine", Set(2...6)) }
                        Button("Weekends") { create("Weekend routine", [1, 7]) }
                    } label: { Image(systemName: "plus").accessibilityLabel("New routine") }
                }
            }
            .confirmationDialog("Delete \(deleting?.name ?? "routine")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { routine in
                Button("Delete routine and its tasks", role: .destructive) { model.perform { try $0.delete(routineID: routine.id) } }
            } message: { _ in Text("Past completions stay in History.") }
        }
    }

    private func row(_ routine: Routine) -> some View {
        let count = model.state.tasks(in: routine).count
        return VStack(alignment: .leading, spacing: 4) {
            Text(routine.name).foregroundStyle(routine.isActive ? ink.text : ink.secondary)
            Text("\(routine.isActive ? Format.weekdays(routine.days) : "Paused") · \(count) \(count == 1 ? "task" : "tasks")")
                .font(.caption).foregroundStyle(ink.secondary)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func create(_ name: String, _ days: Set<Int>) {
        let routine = Routine(name: name, days: days, order: (model.state.routines.map(\.order).max() ?? -1) + 1)
        if model.perform({ try $0.save(routine) }) { path = [routine.id] }
    }
}

struct RoutineDetail: View {
    let id: UUID
    @Binding var editing: EditorTarget?
    @Environment(AppModel.self) private var model
    @Environment(\.ink) private var ink
    @State private var name = ""
    @State private var deleting: RoutineTask?
    @FocusState private var isNaming: Bool

    private var routine: Routine? { model.state.routines.first { $0.id == id } }

    var body: some View {
        if let routine {
            List {
                settings(routine)
                tasks(routine)
                archived(routine)
            }
            .panel(ink)
            .navigationTitle(routine.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    EditButton()
                    Button { editing = model.newTask(in: id) } label: { Image(systemName: "plus") }.accessibilityLabel("New task")
                }
            }
            .onAppear { name = routine.name }
            .onChange(of: isNaming) { _, focused in if !focused { rename(routine) } }
            .onDisappear { rename(routine) }
            .confirmationDialog("Delete \(deleting?.name ?? "task")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { task in
                Button("Delete task", role: .destructive) { model.perform { try $0.delete(taskID: task.id) } }
            } message: { _ in Text("Past completions stay in History.") }
        } else {
            Text("This routine was deleted.").foregroundStyle(ink.secondary)
        }
    }

    private func settings(_ routine: Routine) -> some View {
        Section {
            TextField("Name", text: $name).focused($isNaming).submitLabel(.done)
            Toggle("Active", isOn: update(routine, \.isActive))
            VStack(alignment: .leading, spacing: 10) {
                MicroLabel("Runs on")
                WeekdayPicker(days: update(routine, \.days))
            }
            .padding(.vertical, 4)
            Picker("Order", selection: update(routine, \.manualOrder)) {
                Text("By time").tag(false)
                Text("Manual").tag(true)
            }
        } header: { MicroLabel("Routine") }
        .listRowBackground(ink.surface)
    }

    private func tasks(_ routine: Routine) -> some View {
        let tasks = model.state.tasks(in: routine)
        let shared = Dictionary(grouping: tasks.compactMap(\.minute), by: { $0 }).filter { $0.value.count > 1 }
        return Section {
            ForEach(tasks) { task in
                Button { editing = EditorTarget(task: task, isNew: false) } label: {
                    row(task, sharesTime: !routine.manualOrder && task.minute.map { shared[$0] != nil } ?? false)
                }
                .swipeActions(edge: .trailing) {
                    Button("Delete") { deleting = task }.tint(ink.accent)
                    Button("Archive") { change(task) { $0.isArchived = true } }.tint(ink.secondary)
                }
                .swipeActions(edge: .leading) { pauseButton(task).tint(ink.completed) }
                .contextMenu {
                    pauseButton(task)
                    Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicate(task) }
                    Button("Archive", systemImage: "archivebox") { change(task) { $0.isArchived = true } }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = task }
                }
            }
            .onMove { from, to in
                var ids = tasks.map(\.id)
                ids.move(fromOffsets: from, toOffset: to)
                model.perform { try $0.reorder(tasks: ids) }
            }
            if tasks.isEmpty { Text("No tasks yet.").foregroundStyle(ink.secondary) }
        } header: { MicroLabel("Tasks") } footer: {
            Text(routine.manualOrder ? "Drag to set the order. Times are shown but do not sort the list."
                 : "Sorted by time. Drag tasks marked = to choose which comes first when times match.")
                .foregroundStyle(ink.secondary)
        }
        .listRowBackground(ink.surface)
    }

    @ViewBuilder
    private func archived(_ routine: Routine) -> some View {
        let tasks = model.state.tasks.filter { $0.routineID == routine.id && $0.isArchived }
        if !tasks.isEmpty {
            Section {
                ForEach(tasks) { task in
                    HStack {
                        Text(task.name).foregroundStyle(ink.secondary)
                        Spacer()
                        Button("Restore") { change(task) { $0.isArchived = false } }.buttonStyle(.borderless)
                    }
                    .swipeActions { Button("Delete") { deleting = task }.tint(ink.accent) }
                }
            } header: { MicroLabel("Archived") }
            .listRowBackground(ink.surface)
        }
    }

    private func row(_ task: RoutineTask, sharesTime: Bool) -> some View {
        let paused = task.isPaused(on: model.state.today)
        return HStack(spacing: 12) {
            Text(task.minute.map { Format.time($0, model.settings.timeStyle) } ?? "--:--")
                .font(.system(.subheadline, design: .monospaced)).foregroundStyle(ink.secondary)
            if sharesTime {
                Text("=").font(.system(.subheadline, design: .monospaced, weight: .bold)).foregroundStyle(ink.accent)
                    .accessibilityLabel("Shares its time with another task")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(task.name).foregroundStyle(paused ? ink.secondary : ink.text)
                Text(paused ? task.resumesOn.map { "Paused until \(Format.date($0, model.settings.dateStyle))" } ?? "Paused" : Format.rule(task.schedule.rule))
                    .font(.caption).foregroundStyle(ink.secondary)
            }
            Spacer(minLength: 0)
            if let symbol = task.symbol {
                Image(systemName: symbol).font(.footnote).foregroundStyle(task.accent.map { Color(hex: $0) } ?? ink.secondary).accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }

    private func pauseButton(_ task: RoutineTask) -> some View {
        let paused = task.isPaused(on: model.state.today)
        return Button(paused ? "Resume" : "Pause", systemImage: paused ? "play" : "pause") {
            change(task) { $0.isActive = paused; $0.resumesOn = nil }
        }
    }

    private func change(_ task: RoutineTask, _ edit: (inout RoutineTask) -> Void) {
        var task = task
        edit(&task)
        model.perform { try $0.save([task]) }
    }

    private func update<T>(_ routine: Routine, _ path: WritableKeyPath<Routine, T>) -> Binding<T> {
        Binding(get: { routine[keyPath: path] }, set: { value in
            var routine = routine
            routine[keyPath: path] = value
            model.perform { try $0.save(routine) }
        })
    }

    private func rename(_ routine: Routine) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Uses the current version, so leaving the screen cannot undo another edit or a deletion.
        guard !trimmed.isEmpty, var current = self.routine, trimmed != current.name else { return }
        current.name = trimmed
        model.perform { try $0.save(current) }
    }
}
