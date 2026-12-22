import SwiftUI
import SwiftData
import VoiceScopeCore

enum MicrophoneReadiness: Equatable {
    case disconnected, waitingForSignal, tooQuiet, ready, tooLoud

    var allowsRecording: Bool { self == .ready }
    var shortLabel: String {
        switch self {
        case .disconnected: "MIC NOT CONNECTED"
        case .waitingForSignal: "SPEAK TO SET LEVEL"
        case .tooQuiet: "MIC OUT OF RANGE · TOO QUIET"
        case .ready: "MIC LEVEL READY"
        case .tooLoud: "MIC OUT OF RANGE · TOO LOUD"
        }
    }
    var actionLabel: String {
        switch self {
        case .disconnected: "Microphone not connected"
        case .waitingForSignal: "Speak to set microphone level"
        case .tooQuiet: "Microphone too quiet — move closer"
        case .ready: "Start recording"
        case .tooLoud: "Microphone too loud — move back"
        }
    }
}

struct ReflectionContext: Identifiable, Equatable {
    let id: UUID
    let title: String
    let createdAt: Date
    let notes: String
}

@MainActor @Observable
final class AppModel {
    let access = Membership()
    let coach = Coach()
    let capture: CaptureCoordinator
    let repository: LocalSessionRepository
    let context: ModelContext
    let coaching = CoachingService()
    let transcription = TranscriptionService()
    let topics = PracticeTopicService()
    var goal: PracticeGoal {
        didSet {
            guard goal.isValid else { return }
            if let data = try? JSONEncoder().encode(goal) { UserDefaults.standard.set(data, forKey: "practiceGoal") }
            if !isRecording { capture.updateGoal(goal) }
        }
    }
    var mode: RecordingKind = .video
    var targetDuration: Double {
        didSet { UserDefaults.standard.set(targetDuration, forKey: "practiceDuration") }
    }
    var retryExercise: Exercise?
    var sessionExercise: String?
    var promptEnabled = true
    var prompt = ""
    var promptSource = ""
    var isGeneratingTopic = false
    var selectedFocus: String {
        didSet { UserDefaults.standard.set(selectedFocus, forKey: "practiceFocus") }
    }
    var actionGoals: [String] {
        didSet {
            if let data = try? JSONEncoder().encode(actionGoals) { UserDefaults.standard.set(data, forKey: "actionGoals.v1") }
        }
    }
    var isPreparing = false
    var isReady = false
    var isRecording = false
    var isSaving = false
    var live: LivePitch?
    var elapsed = 0.0
    var startedAt: Date?
    var error: String?
    var message: String?
    var orphanFiles = [URL]()
    var storageBytes: Int64 = 0
    private var goalsForNextRecording: [String]?
    private var reflectionNotesForNextRecording: String?
    private var reflectionTitleForNextRecording: String?
    private var activeSession: RecordingSession?
    private var processing = Set<UUID>()
    private var processingTasks = [UUID: Task<Void, Never>]()
    private var captureGeneration = UUID()
    private var usableMicrophoneFrames = 0
    @ObservationIgnored private var liveUpdatesTask: Task<Void, Never>?

    init(context: ModelContext, repository: LocalSessionRepository, capture: CaptureCoordinator = CaptureCoordinator()) {
        self.context = context; self.repository = repository; self.capture = capture
        let savedDuration = UserDefaults.standard.double(forKey: "practiceDuration")
        targetDuration = (60...7200).contains(savedDuration) ? savedDuration : 300
        selectedFocus = UserDefaults.standard.string(forKey: "practiceFocus") ?? "Pitch consistency"
        actionGoals = UserDefaults.standard.data(forKey: "actionGoals.v1").flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
        goal = UserDefaults.standard.data(forKey: "practiceGoal").flatMap { try? JSONDecoder().decode(PracticeGoal.self, from: $0) }.flatMap { $0.isValid ? $0 : nil } ?? PracticeGoal()
        let (updates, continuation) = AsyncStream.makeStream(of: LivePitch.self, bufferingPolicy: .bufferingNewest(1))
        capture.analysis.onUpdate = { continuation.yield($0) }
        liveUpdatesTask = Task { [weak self] in
            for await value in updates {
                guard let self else { return }
                guard self.isReady else { continue }
                self.live = value
                if MicrophoneLevelGate.classify(value.current.levelDBFS) == .usable {
                    self.usableMicrophoneFrames = min(10, self.usableMicrophoneFrames + 1)
                } else {
                    self.usableMicrophoneFrames = 0
                }
                if self.isRecording { self.elapsed = value.current.time }
            }
        }
        capture.onInterruption = { [weak self] text in
            Task { @MainActor in
                guard let self, self.isRecording else { return }
                self.message = text
                await self.stopRecording()
            }
        }
        capture.onFailure = { [weak self] text in
            Task { @MainActor in self?.error = text }
        }
    }
    deinit { liveUpdatesTask?.cancel() }

    let focusOptions = ["Pitch consistency", "Clear communication", "Resonance", "Pacing", "Expression", "Everyday confidence"]

    var microphoneReadiness: MicrophoneReadiness {
        guard isReady, capture.hasConnectedMicrophone else { return .disconnected }
        guard let level = live?.current.levelDBFS else { return .waitingForSignal }
        switch MicrophoneLevelGate.classify(level) {
        case .tooQuiet: return .tooQuiet
        case .tooLoud: return .tooLoud
        case .usable: break
        }
        return usableMicrophoneFrames >= 5 ? .ready : .waitingForSignal
    }

    func generatePracticeTopic() async {
        guard !isGeneratingTopic, !isRecording else { return }
        isGeneratingTopic = true
        defer { isGeneratingTopic = false }
        var query = FetchDescriptor<RecordingSession>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        query.fetchLimit = 12
        var recent = (try? context.fetch(query).compactMap(\.promptText)) ?? []
        if !prompt.isEmpty { recent.insert(prompt, at: 0) }
        let result = await topics.generate(focus: selectedFocus, durationMinutes: Int(targetDuration / 60), recent: recent)
        guard !isRecording, !Task.isCancelled else { return }
        prompt = result.prompt
        promptSource = result.source
        UserDefaults.standard.set(prompt, forKey: "lastPrompt")
        promptEnabled = true
    }

    func setTargetDuration(minutes: Int) {
        targetDuration = Double(min(120, max(1, minutes)) * 60)
    }

    func acceptGoal(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !actionGoals.contains(clean) else { return }
        actionGoals.append(clean)
    }

    func removeGoal(_ text: String) { actionGoals.removeAll { $0 == text } }

    func latestReflectionContext() -> ReflectionContext? {
        var descriptor = FetchDescriptor<RecordingSession>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 50
        guard let session = try? context.fetch(descriptor).first(where: { !$0.reflectionSummary.isEmpty }) else { return nil }
        return ReflectionContext(id: session.id, title: session.title, createdAt: session.createdAt, notes: session.reflectionSummary)
    }

    func configureNextRecording(reflection: ReflectionContext?, goals: [String], saveGoals: Bool) {
        let cleanGoals = goals.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.reduce(into: [String]()) {
            if !$0.contains($1) { $0.append($1) }
        }
        goalsForNextRecording = cleanGoals
        reflectionNotesForNextRecording = reflection?.notes
        reflectionTitleForNextRecording = reflection?.title
        if saveGoals { actionGoals = cleanGoals }
    }

    func prepare() async {
        guard !isPreparing, !isRecording else { return }
        isPreparing = true; isReady = false; live = nil; usableMicrophoneFrames = 0
        let generation = UUID()
        captureGeneration = generation
        defer { isPreparing = false }
        do {
            try await capture.prepare(video: mode == .video)
            guard captureGeneration == generation else { capture.shutdown(); return }
            capture.updateGoal(goal)
            isReady = true
        } catch { self.error = error.localizedDescription }
    }

    func startRecording() async {
        guard access.allowed else { error = "Open Settings to review your subscription."; return }
        guard isReady, !isRecording, !isSaving else { return }
        guard microphoneReadiness.allowsRecording else {
            message = "Recording did not start. \(microphoneReadiness.shortLabel.capitalized)."
            return
        }
        isPreparing = true
        defer { isPreparing = false }
        var createdID: UUID?
        let generation = captureGeneration
        do {
            let exercise = sessionExercise ?? (promptEnabled ? "Reading prompt" : "Free speech")
            let draft = try await repository.makeDraft(kind: mode, goal: goal, exercise: exercise)
            createdID = draft.id
            let sessionGoals = goalsForNextRecording ?? actionGoals
            let record = try RecordingSession(id: draft.id, title: sessionExercise ?? (mode == .video ? "Video practice" : "Voice practice"), kind: mode, goal: goal, exercise: draft.exercise, promptText: promptEnabled ? prompt : nil, focusName: sessionExercise ?? selectedFocus, goalsAtCapture: sessionGoals, priorReflectionNotes: reflectionNotesForNextRecording, priorReflectionTitle: reflectionTitleForNextRecording, mediaPath: "\(draft.id.uuidString)/\(draft.temporaryURL.lastPathComponent)", archivePath: "\(draft.id.uuidString)/pitch.v1.json")
            context.insert(record); try context.save()
            activeSession = record
            try await capture.start(draft)
            live = nil; elapsed = 0; startedAt = Date(); isRecording = true
            if captureGeneration != generation { await stopRecording() }
        } catch {
            if let record = activeSession { context.delete(record); try? context.save() }
            activeSession = nil
            if let createdID { try? await repository.delete(sessionID: createdID) }
            self.error = error.localizedDescription
        }
    }

    @discardableResult
    func stopRecording() async -> RecordingSession? {
        guard isRecording, !isSaving, let record = activeSession else { return nil }
        isRecording = false; isSaving = true; isReady = false; startedAt = nil; live = nil
        defer { isSaving = false; activeSession = nil; capture.shutdown() }
        do {
            let result = try await capture.stop()
            let paths = try await repository.finalize(result)
            record.mediaPath = paths.media; record.archivePath = paths.archive
            record.duration = result.duration
            record.recordingCondition = result.recordingCondition
            record.metricsData = try JSONEncoder().encode(result.archive.metrics)
            record.recordingState = ProcessingState.complete.rawValue
            record.analysisState = ProcessingState.complete.rawValue
            record.recoverableError = result.warning
            try context.save()
            elapsed = result.duration
            coach.record(record)
            message = "Recording saved."
            Task { await self.process(record) }
            return record
        } catch {
            record.recordingState = ProcessingState.failed.rawValue
            record.recoverableError = error.localizedDescription
            try? context.save()
            self.error = error.localizedDescription
            return nil
        }
    }

    func suspendCapture() async {
        captureGeneration = UUID()
        if isRecording { await stopRecording() }
        isReady = false; live = nil; capture.shutdown()
    }

    func process(_ record: RecordingSession, retryTranscription: Bool = true, retryCoaching: Bool = true) async {
        guard !processing.contains(record.id), record.recordingState == ProcessingState.complete.rawValue else { return }
        processing.insert(record.id)
        let job = Task { await self.performProcessing(record, retryTranscription: retryTranscription, retryCoaching: retryCoaching) }
        processingTasks[record.id] = job
        await job.value
        processing.remove(record.id); processingTasks[record.id] = nil
    }

    func cancelProcessing(_ id: UUID) { processingTasks[id]?.cancel() }

    /// A report is a snapshot of the transcript and metrics that produced it. Never leave a
    /// stale report looking current after the user changes transcript evidence.
    func invalidateCoaching(for record: RecordingSession, reason: String) {
        record.reportData = nil
        record.coachingState = ProcessingState.pending.rawValue
        record.coachingError = reason
        do { try context.save() } catch { self.error = error.localizedDescription }
    }

    private func performProcessing(_ record: RecordingSession, retryTranscription: Bool, retryCoaching: Bool) async {
        if retryCoaching, record.report == nil, let metrics = record.metrics {
            let baseline = try? await DeterministicCoachingProvider().report(metrics: metrics, goal: record.goal, transcript: [])
            record.reportData = baseline.flatMap { try? JSONEncoder().encode($0) }
            record.coachingState = ProcessingState.complete.rawValue
            try? context.save()
        }
        if retryTranscription {
            invalidateCoaching(for: record, reason: "Transcription is being refreshed. Communication feedback will update when it finishes.")
            record.transcriptionState = ProcessingState.running.rawValue; record.transcriptionError = nil
            try? context.save()
            do {
                let segments = try await transcription.transcribe(url: repository.url(for: record.mediaPath))
                record.transcriptData = try JSONEncoder().encode(segments)
                record.transcriptionState = ProcessingState.complete.rawValue
            } catch is CancellationError {
                record.transcriptionState = ProcessingState.cancelled.rawValue
            } catch {
                record.transcriptionState = ProcessingState.unavailable.rawValue
                record.transcriptionError = error.localizedDescription
            }
            try? context.save()
        }
        guard !Task.isCancelled else { try? context.save(); return }
        if (retryCoaching || retryTranscription), let metrics = record.metrics {
            record.coachingState = ProcessingState.running.rawValue
            record.coachingError = nil
            let report = await coaching.report(metrics: metrics, goal: record.goal, transcript: record.transcript)
            record.reportData = try? JSONEncoder().encode(report)
            record.coachingState = ProcessingState.complete.rawValue
            try? context.save()
        }
    }

    func delete(_ record: RecordingSession) async {
        guard record.id != activeSession?.id, !processing.contains(record.id) else { error = "This session is still processing. Try again after it finishes."; return }
        do {
            try await repository.delete(sessionID: record.id)
            context.delete(record); try context.save()
        } catch { self.error = error.localizedDescription }
    }

    func reconcile() async {
        do {
            let records = try context.fetch(FetchDescriptor<RecordingSession>())
            for record in records {
                guard record.id != activeSession?.id, !processing.contains(record.id) else { continue }
                if [ProcessingState.running.rawValue, ProcessingState.interrupted.rawValue, ProcessingState.failed.rawValue].contains(record.recordingState) {
                    if let recovered = try? await repository.finalizedFiles(id: record.id, kind: record.kind) {
                        record.mediaPath = recovered.media; record.archivePath = recovered.archive
                        record.metricsData = try JSONEncoder().encode(recovered.metrics)
                        record.duration = recovered.metrics.timelineDuration
                        record.recordingState = ProcessingState.complete.rawValue
                        record.analysisState = ProcessingState.complete.rawValue
                        record.recoverableError = "Recovered a finalized recording after an interrupted library save."
                    } else {
                        record.recordingState = ProcessingState.interrupted.rawValue
                        record.recoverableError = "Recording was interrupted before finalization. Any remaining media is retained for recovery."
                    }
                }
                if record.recordingState == ProcessingState.complete.rawValue,
                   !(try await repository.exists(path: record.mediaPath)) {
                    record.recoverableError = "The media file is missing. Analysis and notes are still available."
                }
                if record.transcriptionState == ProcessingState.running.rawValue { record.transcriptionState = ProcessingState.interrupted.rawValue }
                if record.coachingState == ProcessingState.running.rawValue { record.coachingState = ProcessingState.interrupted.rawValue }
            }
            orphanFiles = try await repository.orphanDirectories(knownIDs: Set(records.map(\.id)))
            storageBytes = try await repository.storageBytes()
            try context.save()
        } catch { self.error = error.localizedDescription }
    }

    func deleteAll() async {
        guard !isRecording, !isSaving, processing.isEmpty else { error = "Wait until recording and processing finish before deleting all data."; return }
        do {
            try await repository.deleteAll()
            try context.delete(model: RecordingSession.self); try context.save()
            coach.clearHistory()
            orphanFiles = []; storageBytes = 0
        } catch { self.error = error.localizedDescription }
    }
}
