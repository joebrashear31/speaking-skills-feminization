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
                ContentUnavailableView("Library unavailable", systemImage: "externaldrive.badge.exclamationmark", description: Text(startupError ?? "Unlock your iPhone and reopen Femme Voicifier to try again."))
            }
        }
    }
}

struct RootView: View {
    @Bindable var model: AppModel
    @State private var tab = 0
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { PracticeView(model: model) }.tabItem { Label("Practice", systemImage: "waveform") }.tag(0)
            NavigationStack { RecordingsView(model: model) }.tabItem { Label("Recordings", systemImage: "play.rectangle") }.tag(1)
            NavigationStack { ProgressViewScreen(model: model) }.tabItem { Label("Progress", systemImage: "chart.xyaxis.line") }.tag(2)
            NavigationStack { SettingsView(model: model) }.tabItem { Label("Settings", systemImage: "slider.horizontal.3") }.tag(3)
        }
        .tint(Theme.mint)
        .environment(model)
        .task { await model.reconcile() }
        .onChange(of: tab) { _, value in if value != 0 { Task { await model.suspendCapture() } } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { Task { await model.suspendCapture() } } }
        .alert("Femme Voicifier", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK", role: .cancel) { model.error = nil }
            Button("iPhone Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
        } message: { Text(model.error ?? "") }
    }
}
