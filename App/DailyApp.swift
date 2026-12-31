import BackgroundTasks
import DailyCore
import SwiftUI

@main
struct DailyApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase
    static let refreshTask = "daily.refresh-reminders"

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
        .onChange(of: phase) { _, phase in
            if phase == .active { model.reload() }
            if phase == .background { Self.scheduleRefresh() }
        }
        // iOS holds only 64 reminders at once; this tops them up when the app is not being opened.
        .backgroundTask(.appRefresh(Self.refreshTask)) {
            await Self.scheduleRefresh()
            if let state = try? SharedStore.open().load() { await Reminders.reschedule(state) }
        }
    }

    @MainActor
    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTask)
        request.earliestBeginDate = .now.addingTimeInterval(12 * 3600)
        // Fails when the user has turned Background App Refresh off; reminders still refresh on each launch.
        try? BGTaskScheduler.shared.submit(request)
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var tab = Tab.today
    @State private var editing: EditorTarget?

    enum Tab { case today, routines, history, customize }

    var body: some View {
        @Bindable var model = model
        let palette = model.settings.palette(dark: colorScheme == .dark)
        Group {
            if let failure = model.loadFailure {
                FailureView(message: failure)
            } else if !model.state.isOnboarded {
                WelcomeView()
            } else {
                TabView(selection: $tab) {
                    TodayView(editing: $editing).tabItem { Label("Today", systemImage: "checklist") }.tag(Tab.today)
                    RoutinesView(editing: $editing).tabItem { Label("Routines", systemImage: "list.bullet.rectangle") }.tag(Tab.routines)
                    HistoryView().tabItem { Label("History", systemImage: "calendar") }.tag(Tab.history)
                    CustomizeView().tabItem { Label("Customize", systemImage: "slider.horizontal.3") }.tag(Tab.customize)
                }
            }
        }
        .environment(\.ink, Ink(palette))
        .tint(Color(hex: palette.accent))
        .preferredColorScheme(model.settings.followsSystem ? nil : palette.isDark ? .dark : .light)
        .sheet(item: $editing) { target in
            TaskEditor(target: target).environment(\.ink, Ink(palette)).environment(model)
        }
        .alert("Not saved", isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } })) {
            Button("OK") { model.failure = nil }
        } message: {
            Text(model.failure ?? "")
        }
        .onOpenURL(perform: open)
    }

    private func open(_ url: URL) {
        guard let link = DeepLink(url) else { return }
        model.reload()
        guard model.loadFailure == nil, model.state.isOnboarded else { return }
        tab = .today
        switch link {
        case .today: editing = nil
        case .add(let routine): editing = model.newTask(in: routine)
        case .task(let id): editing = model.state.tasks.first { $0.id == id }.map { EditorTarget(task: $0, isNew: false) }
        }
    }
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ink) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Spacer()
            ProgressGauge(done: 3, total: 10, style: .segments, cells: 10, lit: ink.accent, unlit: ink.divider)
                .frame(width: 120, height: 10)
            Text("DAILY").font(.system(.largeTitle, weight: .bold)).tracking(6).foregroundStyle(ink.text)
            Text("A routine checklist for your Home Screen. Start from an example you can edit, or from nothing.")
                .foregroundStyle(ink.secondary)
            Spacer()
            VStack(spacing: 12) {
                PanelButton("Start with an example routine", prominent: true) {
                    let starter = Starter.routine(today: model.state.today)
                    begin(starter.routine, starter.tasks)
                }
                PanelButton("Start empty") { begin(Routine(name: "Daily routine"), []) }
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(ink.background)
    }

    private func begin(_ routine: Routine, _ tasks: [RoutineTask]) {
        model.perform {
            try $0.save(routine, with: tasks)
            try $0.finishOnboarding()
        }
    }
}

/// Shown instead of the app when its data cannot be read. Nothing is discarded without consent.
struct FailureView: View {
    let message: String
    @Environment(AppModel.self) private var model
    @Environment(\.ink) private var ink
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("DATA UNAVAILABLE").font(.headline).tracking(2).foregroundStyle(ink.text)
            Text(message).foregroundStyle(ink.secondary)
            PanelButton("Try again", prominent: true) { model.reload() }
            PanelButton("Set the damaged file aside and start over") { confirming = true }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(ink.background)
        .confirmationDialog("Start over?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Start over", role: .destructive) { model.perform { try $0.setAsideDamagedFile() } }
        } message: {
            Text("Your current file is kept, but the app will be empty. You can then restore a backup in Customize.")
        }
    }
}
