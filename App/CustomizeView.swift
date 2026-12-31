import DailyCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct CustomizeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ink) private var ink
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @State private var title = ""
    @FocusState private var isTitling: Bool
    @State private var remindersDenied = false
    @State private var export: BackupFile?
    @State private var isImporting = false
    @State private var pendingRestore: Backup?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                WidgetPreview()
                Form {
                    Group {
                        theme
                        layout
                        display
                        day
                        reminders
                        data
                        help
                    }
                    .listRowBackground(ink.surface)
                }
                .panel(ink)
            }
            .background(ink.background)
            .navigationTitle("Customize").navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { title = model.settings.title }
        .onChange(of: isTitling) { _, focused in if !focused { saveTitle() } }
        .onDisappear(perform: saveTitle)
    }

    private func setting<T>(_ path: WritableKeyPath<Preferences, T>) -> Binding<T> {
        Binding(get: { model.settings[keyPath: path] }, set: { value in
            var settings = model.settings
            settings[keyPath: path] = value
            model.save(settings)
        })
    }

    private func saveTitle() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != model.settings.title { setting(\.title).wrappedValue = trimmed }
    }

    // MARK: Sections

    private var theme: some View {
        Section {
            ThemeStrip(selection: setting(\.themeID), custom: model.settings.customPalette)
            Toggle("Match light and dark mode", isOn: setting(\.followsSystem))
            if model.settings.followsSystem {
                MicroLabel("In light mode")
                ThemeStrip(selection: setting(\.lightThemeID), custom: model.settings.customPalette)
            }
            NavigationLink("Custom colours") { PaletteEditor() }
        } header: { MicroLabel("Theme") }
    }

    private var layout: some View {
        Section {
            picker("Typeface", \.font, [.grotesk: "Grotesk", .mono: "Monospaced", .condensed: "Condensed"])
            picker("Text size", \.textSize, [.small: "Small", .medium: "Medium", .large: "Large", .extraLarge: "Extra large"])
            picker("Row density", \.density, [.compact: "Compact", .standard: "Standard", .roomy: "Roomy"])
            picker("Checkbox", \.checkbox, [.check: "Check mark", .solid: "Solid", .cross: "Cross"])
            picker("Progress", \.progress, [.segments: "Segments", .dots: "Dots", .line: "Line"])
        } header: { MicroLabel("Type and layout") } footer: {
            Text("Rows never shrink below a comfortable height, so larger text shows fewer tasks per page.").foregroundStyle(ink.secondary)
        }
    }

    private var display: some View {
        Section {
            TextField("Widget title (routine name)", text: $title).focused($isTitling).submitLabel(.done)
            picker("Mode", \.mode, [.focus: "Focus", .chronological: "Chronological", .hideCompleted: "Hide completed", .all: "All tasks"])
            Toggle("Show completed tasks", isOn: setting(\.showsCompleted))
                .disabled(model.settings.mode == .all || model.settings.mode == .hideCompleted)
            Toggle("Show times", isOn: setting(\.showsTimes))
            Toggle("Show categories", isOn: setting(\.showsCategories))
            picker("Time format", \.timeStyle, [.h24: "24-hour", .h12: "12-hour", .system: "System"])
            picker("Date format", \.dateStyle, Dictionary(uniqueKeysWithValues: DateStyle.allCases.map { ($0, Format.date(model.state.today, $0)) }))
        } header: { MicroLabel("Display") } footer: { Text(modeNote).foregroundStyle(ink.secondary) }
    }

    private var modeNote: String {
        switch model.settings.mode {
        case .focus: "Focus: current and upcoming tasks first, with late ones kept in view. Completed tasks are on the previous page."
        case .chronological: "Chronological: the whole day in order, opening on the current page."
        case .hideCompleted: "Hide completed: only what is left. Completed tasks are on the previous page."
        case .all: "All tasks: everything stays in place, starting from the top."
        }
    }

    private var day: some View {
        Section {
            Picker("New day starts at", selection: setting(\.resetMinute)) {
                ForEach(Array(stride(from: 0, to: 720, by: 30)), id: \.self) { Text(Format.time($0, model.settings.timeStyle)).tag($0) }
            }
            Toggle("Show streak", isOn: setting(\.showsStreak))
            if model.settings.showsStreak {
                Picker("A day counts at", selection: setting(\.streakGoal)) {
                    ForEach([50, 60, 70, 80, 90, 100], id: \.self) { Text("\($0)%").tag($0) }
                }
            }
        } header: { MicroLabel("Day") } footer: {
            Text("Tasks before this time belong to the previous day.").foregroundStyle(ink.secondary)
        }
    }

    private var reminders: some View {
        Section {
            Toggle("Reminders", isOn: Binding(get: { model.settings.remindersEnabled }, set: { isOn in
                guard isOn else { setting(\.remindersEnabled).wrappedValue = false; return }
                Task {
                    let allowed = await Reminders.requestPermission()
                    remindersDenied = !allowed
                    if allowed { setting(\.remindersEnabled).wrappedValue = true }
                }
            }))
            if remindersDenied {
                Button("Allow notifications in Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
        } header: { MicroLabel("Reminders") } footer: {
            Text("Choose which tasks remind you in each task's editor.").foregroundStyle(ink.secondary)
        }
    }

    private var data: some View {
        Section {
            Button("Export backup") { model.perform { export = BackupFile(data: try $0.backup().encoded()) } }
                .fileExporter(isPresented: Binding(get: { export != nil }, set: { if !$0 { export = nil } }), document: export,
                              contentType: .json, defaultFilename: "DAILY \(model.state.today)") { result in
                    if case .failure(let error) = result { model.failure = error.localizedDescription }
                }
            Button("Restore from backup") { isImporting = true }
                .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json], onCompletion: read)
                .confirmationDialog("Replace everything?", isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
                                    titleVisibility: .visible, presenting: pendingRestore) { backup in
                    Button("Replace with this backup", role: .destructive) {
                        if model.perform({ try $0.restore(backup) }) { title = model.settings.title }
                    }
                } message: { backup in
                    Text("The backup from \(backup.exportedAt.formatted(date: .abbreviated, time: .shortened)) has \(backup.tasks.count) tasks and \(backup.records.count) history records. It replaces what is in the app now.")
                }
        } header: { MicroLabel("Data") } footer: {
            Text("Everything stays on this iPhone unless you export it.").foregroundStyle(ink.secondary)
        }
    }

    private var help: some View {
        Section {
            Text("Touch and hold the Home Screen, tap Edit, then Add Widget. Search for DAILY and add the large widget. Touch and hold it to choose a routine, display or theme just for that one.")
                .font(.subheadline).foregroundStyle(ink.secondary)
        } header: { MicroLabel("Add the widget") }
    }

    private func picker<T: Hashable & CaseIterable>(_ label: String, _ path: WritableKeyPath<Preferences, T>, _ names: [T: String]) -> some View {
        Picker(label, selection: setting(path)) {
            ForEach(Array(T.allCases), id: \.self) { Text(names[$0] ?? "").tag($0) }
        }
    }

    private func read(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            pendingRestore = try Backup(data: Data(contentsOf: url))
        } catch { model.failure = error.localizedDescription }
    }
}

/// The real widget view at real size, scaled to fit. Untouchable, so it cannot change data.
private struct WidgetPreview: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    /// Colours being tried out but not saved yet.
    var draft: Palette?
    private let size = CGSize(width: 338, height: 354)
    private let scale = 0.68

    var body: some View {
        let now = Date.now
        let state = shown(now)
        BoardView(input: BoardInput(state: state, now: now))
            .padding(16)
            .frame(width: size.width, height: size.height)
            .background(Color(hex: state.settings.palette(dark: colorScheme == .dark).background))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.gray.opacity(0.35), lineWidth: 1) }
            .scaleEffect(scale)
            .frame(width: size.width * scale, height: size.height * scale)
            .padding(.vertical, 10)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Widget preview")
    }

    private func shown(_ now: Date) -> AppState {
        var state = model.state.agenda().isEmpty ? AppState.sample(now: now) : model.state
        state.settings = model.settings
        if let draft { state.settings.use(draft) }
        return state
    }
}

private struct ThemeStrip: View {
    @Binding var selection: String
    let custom: Palette
    @Environment(\.ink) private var ink

    var body: some View {
        let options = Theme.all + [Theme(id: Theme.customID, name: "Custom", palette: custom)]
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(options) { theme in
                    Button { selection = theme.id } label: { swatch(theme) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(theme.name)
                        .accessibilityAddTraits(selection == theme.id ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        }
    }

    private func swatch(_ theme: Theme) -> some View {
        let colors = Ink(theme.palette)
        return VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                colors.text.frame(width: 34, height: 4)
                colors.secondary.frame(width: 22, height: 4)
                colors.accent.frame(width: 12, height: 4)
            }
            .frame(width: 64, height: 48)
            .background(colors.background, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(selection == theme.id ? ink.accent : ink.divider, lineWidth: selection == theme.id ? 2 : 1)
            }
            Text(theme.name).font(.caption2).foregroundStyle(selection == theme.id ? ink.text : ink.secondary).lineLimit(1)
        }
        .frame(minWidth: 72)
    }
}

/// The theme builder. Starts from whichever theme is in use and warns when text gets hard to read.
private struct PaletteEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ink) private var ink

    @State private var draft: Palette?

    private let fields: [(String, WritableKeyPath<Palette, String>)] = [
        ("Background", \.background), ("Surface", \.surface), ("Text", \.text), ("Secondary text", \.secondary),
        ("Accent", \.accent), ("Dividers", \.divider), ("Completed", \.completed),
    ]

    var body: some View {
        VStack(spacing: 0) {
            WidgetPreview(draft: draft)
            Form {
                Group {
                    Section {
                        ForEach(fields.indices, id: \.self) { index in
                            ColorPicker(fields[index].0, selection: binding(fields[index].1), supportsOpacity: false)
                        }
                    } footer: {
                        if let warning { Text(warning).foregroundStyle(ink.accent) }
                    }
                    Section {
                        Menu("Start from a built-in theme") {
                            ForEach(Theme.all) { theme in Button(theme.name) { draft = theme.palette } }
                        }
                    }
                }
                .listRowBackground(ink.surface)
            }
            .panel(ink)
        }
        .background(ink.background)
        .navigationTitle("Custom colours").navigationBarTitleDisplayMode(.inline)
        // Dragging in the picker sends dozens of colours a second; only the settled one is saved.
        .task(id: draft) {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { save() }
        }
        .onDisappear(perform: save)
    }

    private var current: Palette { draft ?? saved }
    private var saved: Palette { model.settings.themeID == Theme.customID ? model.settings.customPalette : (Theme.all.first { $0.id == model.settings.themeID } ?? .graphite).palette }

    private var warning: String? {
        let p = current
        let weak = fields.filter { ["Text", "Secondary text", "Completed"].contains($0.0) && Palette.contrast(p[keyPath: $0.1], p.background) < 4.5 }
        return weak.isEmpty ? nil : "Hard to read on this background: \(weak.map { $0.0.lowercased() }.joined(separator: ", "))."
    }

    private func binding(_ path: WritableKeyPath<Palette, String>) -> Binding<Color> {
        Binding(get: { Color(hex: current[keyPath: path]) }, set: { color in
            guard let hex = color.hex, hex != current[keyPath: path] else { return }
            var palette = current
            palette[keyPath: path] = hex
            draft = palette
        })
    }

    private func save() {
        guard let draft, draft != saved else { return }
        var settings = model.settings
        settings.use(draft)
        model.save(settings)
    }
}

struct BackupFile: FileDocument {
    static let readableContentTypes = [UTType.json]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
