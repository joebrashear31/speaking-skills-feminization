import SwiftUI
import SwiftData
import VoiceScopeCore

@MainActor @Observable
final class AppModel {
    let capture: CaptureCoordinator
    let repository: LocalSessionRepository
    let context: ModelContext
    let coaching = CoachingService()
    let transcription = TranscriptionService()
    var goal: PracticeGoal {
        didSet {
            guard goal.isValid else { return }
            if let data = try? JSONEncoder().encode(goal) { UserDefaults.standard.set(data, forKey: "practiceGoal") }
            if !isRecording { capture.updateGoal(goal) }
        }
    }
    var mode: RecordingKind = .video
    var targetDuration: Double = 300
    var promptEnabled = true
    var prompt = "Let your voice find an easy rhythm. Take a comfortable breath, and describe one small thing you enjoyed today."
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
    private var activeSession: RecordingSession?
    private var processing = Set<UUID>()
    private var processingTasks = [UUID: Task<Void, Never>]()
    private var captureGeneration = UUID()
    @ObservationIgnored private var liveUpdatesTask: Task<Void, Never>?

    init(context: ModelContext, repository: LocalSessionRepository, capture: CaptureCoordinator = CaptureCoordinator()) {
        self.context = context; self.repository = repository; self.capture = capture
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

    let focusOptions = ["Pitch consistency", "Resonance", "Pacing", "Expression", "Everyday confidence"]

    func chooseSurprisePrompt() {
        let prompts = [
            "Describe a small moment today that made you smile.",
            "Explain how to make a favorite snack to someone who has never tried it.",
            "Tell a friend about a place where you feel comfortable.",
            "Share an opinion about a movie, game, book, or song you enjoy.",
            "Imagine your ideal unhurried morning and talk through it.",
            "Retell a harmless funny misunderstanding from your week."
        ]
        let previous = UserDefaults.standard.string(forKey: "lastPrompt")
        prompt = prompts.filter { $0 != previous }.randomElement() ?? prompts[0]
        UserDefaults.standard.set(prompt, forKey: "lastPrompt")
        promptEnabled = true
    }

    func acceptGoal(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !actionGoals.contains(clean) else { return }
        actionGoals.append(clean)
    }

    func removeGoal(_ text: String) { actionGoals.removeAll { $0 == text } }

    func prepare() async {
        guard !isPreparing, !isRecording else { return }
        isPreparing = true; isReady = false; live = nil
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
        guard isReady, !isRecording, !isSaving else { return }
        isPreparing = true
        defer { isPreparing = false }
        var createdID: UUID?
        let generation = captureGeneration
        do {
            let exercise = promptEnabled ? prompt : "Free speech"
            let draft = try await repository.makeDraft(kind: mode, goal: goal, exercise: exercise)
            createdID = draft.id
            let record = try RecordingSession(id: draft.id, title: mode == .video ? "Video practice" : "Voice practice", kind: mode, goal: goal, exercise: draft.exercise, promptText: promptEnabled ? prompt : nil, focusName: selectedFocus, goalsAtCapture: actionGoals, mediaPath: "\(draft.id.uuidString)/\(draft.temporaryURL.lastPathComponent)", archivePath: "\(draft.id.uuidString)/pitch.v1.json")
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

    func stopRecording() async {
        guard isRecording, !isSaving, let record = activeSession else { return }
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
            message = "Recording saved. Open Recordings to replay it with your pitch trace."
            Task { await self.process(record) }
        } catch {
            record.recordingState = ProcessingState.failed.rawValue
            record.recoverableError = error.localizedDescription
            try? context.save()
            self.error = error.localizedDescription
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
        if retryCoaching, let metrics = record.metrics {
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
            orphanFiles = []; storageBytes = 0
        } catch { self.error = error.localizedDescription }
    }
}
