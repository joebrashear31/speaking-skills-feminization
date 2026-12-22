import Foundation
import SwiftData
import VoiceScopeCore

@Model
final class RecordingSession {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var title: String
    var kindRaw: String
    var duration: Double
    var mediaPath: String
    var archivePath: String
    var goalData: Data
    var metricsData: Data?
    var transcriptData: Data?
    var reportData: Data?
    var exercise: String
    var recordingCondition: String
    var notes: String
    var comfortRating: Int
    var recordingState: String
    var analysisState: String
    var transcriptionState: String
    var coachingState: String
    var recoverableError: String?
    var transcriptionError: String?
    var coachingError: String?
    var promptText: String?
    var focusName: String?
    var goalsAtCaptureData: Data?
    var priorReflectionNotes: String?
    var priorReflectionTitle: String?
    var visualNotes: String?
    var listeningNotes: String?
    var combinedNotes: String?
    var reviewTodos: String?
    var completedPasses: Int?
    var quickReviewed: Bool?
    var archivedAt: Date?
    var reminderDate: Date?
    var observationData: Data?

    var observations: [[String]] {
        get {
            guard let observationData, let rows = try? JSONDecoder().decode([[String]].self, from: observationData), rows.count == 3 else { return [[], [], []] }
            return rows
        }
        set { observationData = try? JSONEncoder().encode(newValue) }
    }

    var reviewCount: Int { min(3, max(0, completedPasses ?? 0)) }
    var isReviewable: Bool { kind == .video && recordingState == ProcessingState.complete.rawValue }
    var isReviewed: Bool { quickReviewed == true || reviewCount == 3 }
    var needsReview: Bool { isReviewable && !isReviewed && archivedAt == nil }

    func setReviewed(_ reviewed: Bool) {
        guard isReviewable else { return }
        quickReviewed = reviewed && reviewCount < 3
        if !reviewed && reviewCount == 3 { completedPasses = 0 }
        if reviewed { reminderDate = nil }
    }

    func setArchived(_ archived: Bool) {
        archivedAt = archived ? Date() : nil
        if archived { reminderDate = nil }
    }

    var reviewLabel: String {
        if isReviewed { return "Reviewed" }
        return switch reviewCount {
        case 0: "Unreviewed"
        case 3: "Reviewed"
        default: "Review in progress · \(reviewCount)/3"
        }
    }

    var reflectionSummary: String {
        var lines = [notes.trimmingCharacters(in: .whitespacesAndNewlines)]
        for (label, text) in [("Visual", visualNotes), ("Audio", listeningNotes), ("Together", combinedNotes), ("To do", reviewTodos)] {
            if let value = text?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                lines.append("\(label): \(value)")
            }
        }
        lines += observations.flatMap { $0 }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    init(id: UUID, title: String, kind: RecordingKind, goal: PracticeGoal, exercise: String, promptText: String? = nil, focusName: String? = nil, goalsAtCapture: [String] = [], priorReflectionNotes: String? = nil, priorReflectionTitle: String? = nil, mediaPath: String, archivePath: String) throws {
        self.id = id; createdAt = Date(); self.title = title; kindRaw = kind.rawValue
        duration = 0; self.mediaPath = mediaPath; self.archivePath = archivePath
        goalData = try JSONEncoder().encode(goal)
        self.exercise = exercise; recordingCondition = "Not recorded"
        self.promptText = promptText; self.focusName = focusName
        goalsAtCaptureData = try JSONEncoder().encode(goalsAtCapture)
        self.priorReflectionNotes = priorReflectionNotes; self.priorReflectionTitle = priorReflectionTitle
        notes = ""; comfortRating = 0
        recordingState = ProcessingState.running.rawValue
        analysisState = ProcessingState.pending.rawValue
        transcriptionState = ProcessingState.pending.rawValue
        coachingState = ProcessingState.pending.rawValue
    }
    var kind: RecordingKind { RecordingKind(rawValue: kindRaw) ?? .audio }
    var goal: PracticeGoal { (try? JSONDecoder().decode(PracticeGoal.self, from: goalData)) ?? PracticeGoal() }
    var metrics: SessionMetrics? { metricsData.flatMap { try? JSONDecoder().decode(SessionMetrics.self, from: $0) } }
    var transcript: [TranscriptSegment] { transcriptData.flatMap { try? JSONDecoder().decode([TranscriptSegment].self, from: $0) } ?? [] }
    var report: CoachingReport? { reportData.flatMap { try? JSONDecoder().decode(CoachingReport.self, from: $0) } }
    var goalsAtCapture: [String] { goalsAtCaptureData.flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [] }
}

struct RecordingDraft: Sendable {
    let id: UUID
    let kind: RecordingKind
    let temporaryURL: URL
    let goal: PracticeGoal
    let exercise: String
}

struct CaptureResult: Sendable {
    let draft: RecordingDraft
    let duration: Double
    let archive: PitchArchive
    let warning: String?
    let recordingCondition: String
    init(draft: RecordingDraft, duration: Double, archive: PitchArchive, warning: String?, recordingCondition: String = "Not recorded") {
        self.draft = draft; self.duration = duration; self.archive = archive
        self.warning = warning; self.recordingCondition = recordingCondition
    }
}
