import Foundation

public struct PracticeGoal: Codable, Equatable, Sendable {
    public var minimumHz: Double
    public var maximumHz: Double
    public var purpose: String
    public var consistencyGoal: Double
    public init(minimumHz: Double = 170, maximumHz: Double = 220, purpose: String = "Explore a comfortable, consistent voice", consistencyGoal: Double = 0.8) {
        self.minimumHz = minimumHz
        self.maximumHz = maximumHz
        self.purpose = purpose
        self.consistencyGoal = consistencyGoal
    }
    public var isValid: Bool {
        minimumHz.isFinite && maximumHz.isFinite && minimumHz >= 60 && maximumHz <= 600 && minimumHz < maximumHz && consistencyGoal.isFinite && (0...1).contains(consistencyGoal)
    }
    public func contains(_ hz: Double) -> Bool { hz >= minimumHz && hz <= maximumHz }
}

public enum RecordingKind: String, Codable, Sendable, CaseIterable { case audio, video }
public enum ProcessingState: String, Codable, Sendable {
    case pending, running, complete, unavailable, failed, cancelled, interrupted
}

/// Each frame describes its own hop interval. Gaps are never bridged for metrics.
public struct PitchSample: Codable, Equatable, Sendable {
    public var time: Double
    public var duration: Double
    public var hertz: Double?
    public var confidence: Double
    public var levelDBFS: Double
    public init(time: Double, duration: Double, hertz: Double?, confidence: Double, levelDBFS: Double) {
        self.time = time; self.duration = duration; self.hertz = hertz
        self.confidence = confidence; self.levelDBFS = levelDBFS
    }
    public var isAccepted: Bool {
        guard let hertz else { return false }
        return time.isFinite && time >= 0 && duration.isFinite && duration > 0 && hertz.isFinite && hertz >= 60 && hertz <= 600 && confidence.isFinite && confidence >= 0.85 && confidence <= 1
    }
}

public struct SessionMetrics: Codable, Equatable, Sendable {
    public var medianHz: Double?
    public var percentile10Hz: Double?
    public var percentile90Hz: Double?
    public var acceptedVoicedDuration: Double
    public var analyzedDuration: Double
    public var timelineDuration: Double
    public var targetOccupancy: Double?
    public var voicedCoverage: Double
    public var meanConfidence: Double?
    public var acceptedFrames: Int
    public var totalFrames: Int
    public var insufficientDataReason: String?
    public var algorithmVersion: String
}

public struct TranscriptSegment: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var start: Double
    public var end: Double
    public var originalText: String
    public var editedText: String?
    public var text: String { editedText ?? originalText }
    public init(start: Double, end: Double, originalText: String, editedText: String? = nil) {
        self.start = start; self.end = end; self.originalText = originalText; self.editedText = editedText
    }
}

public struct CoachingReport: Codable, Equatable, Sendable {
    public var provider: String
    public var summary: String
    public var observations: [String]
    public var suggestions: [String]
    public var limitations: [String]
    public var communicationMetrics: CommunicationMetrics?
    public var strengths: [CommunicationFeedbackItem]?
    public var improvements: [CommunicationFeedbackItem]?
    public init(provider: String, summary: String, observations: [String], suggestions: [String], limitations: [String], communicationMetrics: CommunicationMetrics? = nil, strengths: [CommunicationFeedbackItem]? = nil, improvements: [CommunicationFeedbackItem]? = nil) {
        self.provider = provider; self.summary = summary; self.observations = observations
        self.suggestions = suggestions; self.limitations = limitations
        self.communicationMetrics = communicationMetrics; self.strengths = strengths; self.improvements = improvements
    }
}

public struct CommunicationMetrics: Codable, Equatable, Sendable {
    public var wordCount: Int
    public var wordsPerMinute: Double?
    public var fillerCount: Int
    public var repeatedWordCount: Int
    public var longSegmentCount: Int
    public init(wordCount: Int, wordsPerMinute: Double?, fillerCount: Int, repeatedWordCount: Int, longSegmentCount: Int) {
        self.wordCount = wordCount; self.wordsPerMinute = wordsPerMinute; self.fillerCount = fillerCount
        self.repeatedWordCount = repeatedWordCount; self.longSegmentCount = longSegmentCount
    }
}

public struct CommunicationFeedbackItem: Codable, Equatable, Sendable {
    public var title: String
    public var detail: String
    public var action: String?
    public var start: Double?
    public init(title: String, detail: String, action: String? = nil, start: Double? = nil) {
        self.title = title; self.detail = detail; self.action = action; self.start = start
    }
}

public struct PitchArchive: Codable, Equatable, Sendable {
    public static let currentSchema = 1
    public var schemaVersion = currentSchema
    public var algorithmVersion = YINPitchDetector.version
    public var goal: PracticeGoal
    public var sampleRates: [Double]
    public var droppedAnalysisBuffers: Int
    public var droppedWriterSamples: Int
    public var samples: [PitchSample]
    public var metrics: SessionMetrics
    public init(goal: PracticeGoal, sampleRates: [Double], droppedAnalysisBuffers: Int = 0, droppedWriterSamples: Int = 0, samples: [PitchSample], metrics: SessionMetrics) {
        self.goal = goal; self.sampleRates = sampleRates; self.droppedAnalysisBuffers = droppedAnalysisBuffers
        self.droppedWriterSamples = droppedWriterSamples; self.samples = samples; self.metrics = metrics
    }
    public func validated() throws -> Self {
        guard schemaVersion == Self.currentSchema, goal.isValid,
              sampleRates.allSatisfy({ $0.isFinite && $0 > 0 }),
              samples.allSatisfy({ $0.time.isFinite && $0.time >= 0 && $0.duration.isFinite && $0.duration > 0 && $0.duration <= 0.1 && $0.confidence.isFinite && $0.levelDBFS.isFinite && ($0.hertz == nil || $0.isAccepted) }),
              zip(samples, samples.dropFirst()).allSatisfy({ $0.time <= $1.time }) else {
            throw ArchiveError.invalidData
        }
        return self
    }
    public enum ArchiveError: Error { case invalidData }
}
