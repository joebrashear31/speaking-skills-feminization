import Foundation

public protocol CoachingProvider: Sendable {
    func report(metrics: SessionMetrics, goal: PracticeGoal, transcript: [TranscriptSegment]) async throws -> CoachingReport
}

public struct DeterministicCoachingProvider: CoachingProvider {
    public init() {}
    public func report(metrics: SessionMetrics, goal: PracticeGoal, transcript: [TranscriptSegment]) async throws -> CoachingReport {
        var observations = [String]()
        if let hz = metrics.medianHz { observations.append("Median accepted pitch was \(Int(hz.rounded())) Hz.") }
        if let occupancy = metrics.targetOccupancy {
            observations.append("\(Int((occupancy * 100).rounded()))% of accepted voiced time was within your \(Int(goal.minimumHz))–\(Int(goal.maximumHz)) Hz target.")
        }
        observations.append("Accepted voiced coverage was \(Int((metrics.voicedCoverage * 100).rounded()))% of the session.")
        return CoachingReport(
            provider: "Deterministic · metric-based",
            summary: metrics.insufficientDataReason == nil ? "A snapshot of consistency with your chosen pitch range." : "There is not enough accepted voiced data for pitch statistics.",
            observations: observations,
            suggestions: ["Try a short, comfortable phrase, then replay it while following the pitch trace.", "Use an easy target range and explore small changes without forcing pitch.", "Pause if practice feels uncomfortable; comfort matters more than a percentage."],
            limitations: ["Pitch is one component of voice. This report does not assess resonance, strain, breathiness, pronunciation, emotion, or gender.", "Detector confidence is not a calibrated probability. Accepted voiced duration is not total speaking time."]
        )
    }
}

public enum AnalysisExport {
    public static func csv(_ archive: PitchArchive) -> String {
        var lines = ["time_seconds,duration_seconds,pitch_hz,detector_confidence,level_dbfs,accepted,in_target"]
        for s in archive.samples {
            let hz = s.hertz.map { String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? ""
            lines.append("\(s.time),\(s.duration),\(hz),\(s.confidence),\(s.levelDBFS),\(s.isAccepted),\(s.hertz.map { archive.goal.contains($0) && s.isAccepted } ?? false)")
        }
        return lines.joined(separator: "\n")
    }
}
