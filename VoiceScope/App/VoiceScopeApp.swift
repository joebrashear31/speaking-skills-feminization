import SwiftUI
import SwiftData

@main
struct VoiceScopeApp: App {
    private let container: ModelContainer?
    private let startupError: String?
    @State private var model: AppModel?

    init() {
        do {
            var appRoot = URL.applicationSupportDirectory.appendingPathComponent("VoiceScope", isDirectory: true)
            try FileManager.default.createDirectory(at: appRoot, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            var protection = URLResourceValues()
            protection.isExcludedFromBackup = true
            try appRoot.setResourceValues(protection)
            let schema = Schema([RecordingSession.self])
            let configuration = ModelConfiguration("VoiceScope", schema: schema, url: appRoot.appendingPathComponent("library.store"), cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            self.container = container; startupError = nil
            let root = appRoot.appendingPathComponent("Sessions", isDirectory: true)
            _model = State(initialValue: AppModel(context: container.mainContext, repository: LocalSessionRepository(root: root)))
        } catch { container = nil; startupError = error.localizedDescription }
    }
    var body: some Scene {
        WindowGroup {
            if let model, let container {
                RootView(model: model).modelContainer(container)
            } else {
                ContentUnavailableView("Library unavailable", systemImage: "externaldrive.badge.exclamationmark", description: Text(startupError ?? "Unlock your iPhone and reopen Voicifier to try again."))
            }
        }
    }
}

struct RootView: View {
    @Bindable var model: AppModel
    @State private var tab = 0
    @State private var launchID = UUID()
    @State private var exercise: Exercise?
    @State private var showSetup = false

    private func start(_ selection: Exercise?) {
        guard model.access.allowed else { model.access.showing = true; return }
        exercise = selection
        launchID = UUID()
        showSetup = true
        tab = 1
    }
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        @Bindable var access = model.access
        @Bindable var coach = model.coach
        TabView(selection: $tab) {
            NavigationStack { TodayView(model: model, start: start) }
                .tabItem { Label("Today", systemImage: "sun.max") }.tag(0)
            NavigationStack {
                PracticeView(model: model, preRecordingReviewPresented: $showSetup, exercise: $exercise)
            }.id(launchID).tabItem { Label("Practice", systemImage: "waveform") }.tag(1)
            NavigationStack { ProgressViewScreen(model: model) }
                .tabItem { Label("Progress", systemImage: "chart.xyaxis.line") }.tag(2)
            NavigationStack { TrainingLibrary(model: model, start: start) }
                .tabItem { Label("Library", systemImage: "books.vertical") }.tag(3)
        }
        .tint(Theme.accent)
        .environment(model)
        .modifier(ReminderSync(model: model))
        .sheet(isPresented: $access.showing) { MembershipView().environment(access) }
        .fullScreenCover(isPresented: $coach.setup, onDismiss: {
            if !access.allowed { access.showing = true }
        }) { Setup(model: model, coach: coach) }
        .sheet(isPresented: $coach.calibrating) { NavigationStack { Calibration(model: model, coach: coach) } }
        .task { await access.monitor() }
        .task { coach.reconcileDays() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { coach.reconcileDays(); Task { await access.refresh() } }
        }
        .task { await model.reconcile() }
        .onChange(of: model.retryExercise?.title) { _, _ in
            guard let request = model.retryExercise else { return }
            model.retryExercise = nil
            start(request)
        }
        .onChange(of: tab) { _, value in if value != 1 { Task { await model.suspendCapture() } } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { Task { await model.suspendCapture() } } }
        .alert("Voicifier", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK", role: .cancel) { model.error = nil }
            Button("iPhone Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
        } message: { Text(model.error ?? "") }
    }
}
