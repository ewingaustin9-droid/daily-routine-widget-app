import AppIntents
import DailyCore
import SwiftUI
import WidgetKit

@main
struct DailyWidgets: WidgetBundle {
    var body: some Widget { RoutineWidget() }
}

struct RoutineWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "routine", intent: RoutineWidgetIntent.self, provider: RoutineProvider()) { entry in
            RoutineWidgetView(entry: entry)
        }
        .configurationDisplayName("Daily Routine")
        .description("Your routine as an interactive checklist.")
        .supportedFamilies([.systemLarge])
    }
}

// MARK: - Per-widget configuration

struct RoutineWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Daily Routine"
    static let description = IntentDescription("Choose what this widget shows.")

    @Parameter(title: "Routine", description: "Leave empty to show every routine running today.")
    var routine: RoutineEntity?
    @Parameter(title: "Display", default: .appSetting) var display: DisplayOption
    @Parameter(title: "Theme", default: .appSetting) var theme: ThemeOption

    /// Widgets set up differently keep separate pages.
    var scope: String { [routine?.id ?? "today", display.rawValue, theme.rawValue].joined(separator: "/") }
}

struct RoutineEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Routine"
    static let defaultQuery = RoutineQuery()

    var id: String
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct RoutineQuery: EntityQuery {
    func suggestedEntities() async throws -> [RoutineEntity] {
        try SharedStore.open().load().routines.map { RoutineEntity(id: $0.id.uuidString, name: $0.name) }
    }

    func entities(for identifiers: [String]) async throws -> [RoutineEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }
}

enum DisplayOption: String, AppEnum {
    case appSetting, focus, chronological, hideCompleted, all

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Display"
    static let caseDisplayRepresentations: [DisplayOption: DisplayRepresentation] = [
        .appSetting: "Same as app", .focus: "Focus", .chronological: "Chronological",
        .hideCompleted: "Hide completed", .all: "All tasks",
    ]
    var mode: DisplayMode? { DisplayMode(rawValue: rawValue) }
}

enum ThemeOption: String, AppEnum {
    case appSetting, graphite, lcd, amber, bone, midnight, mono, custom

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Theme"
    static let caseDisplayRepresentations: [ThemeOption: DisplayRepresentation] = [
        .appSetting: "Same as app", .graphite: "Graphite", .lcd: "Vintage LCD", .amber: "Amber Terminal",
        .bone: "Bone", .midnight: "Midnight", .mono: "Monochrome", .custom: "Custom",
    ]
    var themeID: String? { self == .appSetting ? nil : rawValue }
}

// MARK: - Timeline

struct RoutineEntry: TimelineEntry {
    enum Content {
        case board(BoardInput)
        case message(title: String, detail: String)
    }
    var date: Date
    var content: Content
}

struct RoutineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RoutineEntry { .sample() }

    func snapshot(for configuration: RoutineWidgetIntent, in context: Context) async -> RoutineEntry {
        let entry = entries(configuration)[0]
        if context.isPreview, case .message = entry.content { return .sample() }
        return entry
    }

    /// Each task start, task end and day reset for two days is prepared in advance, so the panel
    /// advances and resets by itself even when iOS delays the next refresh.
    func timeline(for configuration: RoutineWidgetIntent, in context: Context) async -> Timeline<RoutineEntry> {
        let entries = entries(configuration)
        if case .message = entries[0].content {
            return Timeline(entries: entries, policy: .after(.now.addingTimeInterval(15 * 60)))
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func entries(_ configuration: RoutineWidgetIntent) -> [RoutineEntry] {
        let now = Date.now
        do {
            let store = try SharedStore.open()
            let state = try store.load(now: now)
            guard state.isOnboarded else {
                return [RoutineEntry(date: now, content: .message(title: "NO ROUTINE YET", detail: "Tap to set one up"))]
            }
            let page = try store.page(scope: configuration.scope)
            // A routine deleted in the app falls back to everything due today.
            let routineID = configuration.routine.flatMap { UUID(uuidString: $0.id) }
                .flatMap { id in state.routines.contains { $0.id == id } ? id : nil }
            var dates = [now] + Board.changes(in: state, routineID: routineID, after: now, clock: state.clock())
            if let expiry = page?.expiry, expiry > now { dates = (dates + [expiry]).sorted() }
            return dates.map { date in
                RoutineEntry(date: date, content: .board(BoardInput(
                    state: state, routineID: routineID, mode: configuration.display.mode,
                    themeID: configuration.theme.themeID, now: date, page: page, scope: configuration.scope)))
            }
        } catch {
            return [RoutineEntry(date: now, content: .message(title: "ROUTINE UNAVAILABLE", detail: "Tap to open DAILY"))]
        }
    }
}

extension RoutineEntry {
    static func sample(done: Int = 3, count: Int = 17, hour: Int = 8, _ adjust: (inout AppState) -> Void = { _ in }) -> RoutineEntry {
        let now = Calendar.current.date(bySettingHour: hour, minute: 10, second: 0, of: .now) ?? .now
        var state = AppState.sample(done: done, count: count, now: now)
        adjust(&state)
        return RoutineEntry(date: now, content: .board(BoardInput(state: state, now: now)))
    }
}

// MARK: - View

struct RoutineWidgetView: View {
    let entry: RoutineEntry
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var palette: Palette {
        if case .board(let input) = entry.content { return input.settings.palette(dark: colorScheme == .dark) }
        return Theme.graphite.palette
    }

    var body: some View {
        // The system's own content margins stay on, so corners and insets match every other widget.
        content.containerBackground(for: .widget) { Color(hex: palette.background) }
    }

    @ViewBuilder
    private var content: some View {
        switch entry.content {
        case .board(let input): BoardView(input: input)
        case .message(let title, let detail):
            let ink = renderingMode == .fullColor ? Ink(palette) : .flattened
            VStack(spacing: 8) {
                Text(title).font(.system(.footnote, weight: .semibold)).tracking(2).foregroundStyle(ink.text)
                Text(detail).font(.footnote).foregroundStyle(ink.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .widgetURL(DeepLink.today.url)
        }
    }
}

// MARK: - Previews: every theme, then every state

#Preview("Themes", as: .systemLarge) { RoutineWidget() } timeline: {
    RoutineEntry.sample { $0.settings.themeID = Theme.graphite.id }
    RoutineEntry.sample { $0.settings.themeID = Theme.lcd.id }
    RoutineEntry.sample { $0.settings.themeID = Theme.amber.id }
    RoutineEntry.sample { $0.settings.themeID = Theme.bone.id }
    RoutineEntry.sample { $0.settings.themeID = Theme.midnight.id }
    RoutineEntry.sample { $0.settings.themeID = Theme.mono.id }
}
#Preview("Focus, late in the day", as: .systemLarge) { RoutineWidget() } timeline: { RoutineEntry.sample(hour: 16) }
#Preview("Chronological", as: .systemLarge) { RoutineWidget() } timeline: { RoutineEntry.sample { $0.settings.mode = .chronological } }
#Preview("Hide completed", as: .systemLarge) { RoutineWidget() } timeline: { RoutineEntry.sample { $0.settings.mode = .hideCompleted } }
#Preview("All tasks", as: .systemLarge) { RoutineWidget() } timeline: { RoutineEntry.sample { $0.settings.mode = .all } }
#Preview("Day complete", as: .systemLarge) { RoutineWidget() } timeline: { RoutineEntry.sample(done: 17, hour: 22) }
#Preview("Empty", as: .systemLarge) { RoutineWidget() } timeline: { RoutineEntry.sample { $0.tasks = [] } }
#Preview("60 tasks", as: .systemLarge) { RoutineWidget() } timeline: { RoutineEntry.sample(done: 20, count: 60, hour: 14) }
#Preview("Long names, roomy", as: .systemLarge) { RoutineWidget() } timeline: {
    RoutineEntry.sample { state in
        state.settings.density = .roomy
        for i in state.tasks.indices { state.tasks[i].name += " with a deliberately long description that cannot fit" }
    }
}
#Preview("Not set up", as: .systemLarge) { RoutineWidget() } timeline: {
    RoutineEntry(date: .now, content: .message(title: "NO ROUTINE YET", detail: "Tap to set one up"))
}
