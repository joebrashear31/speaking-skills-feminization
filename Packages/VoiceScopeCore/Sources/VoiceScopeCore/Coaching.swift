import Foundation

public protocol CoachingProvider: Sendable {
    func report(metrics: SessionMetrics, goal: PracticeGoal, transcript: [TranscriptSegment]) async throws -> CoachingReport
}

public struct DeterministicCoachingProvider: CoachingProvider {
    public init() {}
    public func report(metrics: SessionMetrics, goal: PracticeGoal, transcript: [TranscriptSegment]) async throws -> CoachingReport {
        let communication = Self.communicationAnalysis(transcript)
        var observations = [String]()
        if let hz = metrics.medianHz { observations.append("Median accepted pitch was \(Int(hz.rounded())) Hz.") }
        if let occupancy = metrics.targetOccupancy {
            observations.append("\(Int((occupancy * 100).rounded()))% of accepted voiced time was within your \(Int(goal.minimumHz))–\(Int(goal.maximumHz)) Hz target.")
        }
        observations.append("Accepted voiced coverage was \(Int((metrics.voicedCoverage * 100).rounded()))% of the session.")
        observations.append(contentsOf: communication.observations)
        return CoachingReport(
            provider: transcript.isEmpty ? "Deterministic · metric-based" : "Deterministic · transcript and metric-based",
            summary: transcript.isEmpty ? (metrics.insufficientDataReason == nil ? "A snapshot of consistency with your chosen pitch range." : "There is not enough accepted voiced data for pitch statistics.") : "A communication review of \(communication.metrics.wordCount) transcribed words, focused on clarity and concision.",
            observations: observations,
            suggestions: communication.suggestions,
            limitations: ["Communication counts depend on transcription accuracy and should be treated as prompts for reflection, not judgments.", "Pitch is one component of voice and does not establish clarity, confidence, voice quality, or gender."],
            communicationMetrics: transcript.isEmpty ? nil : communication.metrics,
            strengths: transcript.isEmpty ? nil : communication.strengths,
            improvements: transcript.isEmpty ? nil : communication.improvements
        )
    }

    private static func words(in text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }

    private static func communicationAnalysis(_ transcript: [TranscriptSegment]) -> (metrics: CommunicationMetrics, observations: [String], strengths: [CommunicationFeedbackItem], improvements: [CommunicationFeedbackItem], suggestions: [String]) {
        let ordered = transcript.sorted { $0.start < $1.start }
        let segmentWords = ordered.map { words(in: $0.text) }
        let allWords = segmentWords.flatMap { $0 }
        let duration = ordered.last.map { max(0, $0.end - (ordered.first?.start ?? 0)) } ?? 0
        let pace = duration >= 5 ? Double(allWords.count) / duration * 60 : nil
        let singleFillers: Set<String> = ["um", "uh", "basically", "actually", "literally"]
        let joined = " " + allWords.joined(separator: " ") + " "
        let phraseFillers = [" you know ", " kind of ", " sort of "].reduce(0) { count, phrase in
            count + max(0, joined.components(separatedBy: phrase).count - 1)
        }
        let fillerTotal = allWords.filter(singleFillers.contains).count + phraseFillers
        let repeated = zip(allWords, allWords.dropFirst()).filter { pair in pair.0 == pair.1 }.count
        let longIndices = segmentWords.indices.filter { segmentWords[$0].count >= 35 }
        let resultMetrics = CommunicationMetrics(wordCount: allWords.count, wordsPerMinute: pace, fillerCount: fillerTotal, repeatedWordCount: repeated, longSegmentCount: longIndices.count)

        guard !ordered.isEmpty, !allWords.isEmpty else {
            return (resultMetrics, [], [], [], ["Try a short, comfortable phrase, then replay it while following the pitch trace.", "Use an easy target range and explore small changes without forcing pitch.", "Pause if practice feels uncomfortable; comfort matters more than a percentage."])
        }

        var observations = ["The transcript contains \(allWords.count) words."]
        if let pace { observations.append("Estimated transcript pace was \(Int(pace.rounded())) words per minute.") }
        observations.append("Detected \(fillerTotal) common filler\(fillerTotal == 1 ? "" : "s") and \(repeated) immediately repeated word\(repeated == 1 ? "" : "s").")

        var strengths = [CommunicationFeedbackItem]()
        if fillerTotal <= max(1, allWords.count / 100) {
            strengths.append(.init(title: "Direct wording", detail: "The transcript used few common fillers, which helps the main ideas stay easy to follow."))
        }
        if longIndices.isEmpty {
            strengths.append(.init(title: "Manageable thought length", detail: "The transcript stayed in reasonably sized sections instead of packing many ideas into one passage."))
        }
        if let pace, (100...180).contains(pace) {
            strengths.append(.init(title: "Measured pace", detail: "The estimated pace left room for ideas to land without becoming unusually slow.", start: ordered.first?.start))
        }
        if strengths.isEmpty {
            strengths.append(.init(title: "Completed thought", detail: "You developed the topic across \(allWords.count) transcribed words. That gives you concrete material to refine.", start: ordered.first?.start))
        }

        var improvements = [CommunicationFeedbackItem]()
        if fillerTotal > max(2, allWords.count / 50) {
            let index = segmentWords.indices.max { fillerCount(in: segmentWords[$0], singles: singleFillers) < fillerCount(in: segmentWords[$1], singles: singleFillers) }
            improvements.append(.init(title: "Replace fillers with a pause", detail: "The transcript contains \(fillerTotal) common fillers. A brief silent pause can make the same thought sound more deliberate.", action: "Pause once instead of filling the space while choosing your next phrase.", start: index.map { ordered[$0].start }))
        }
        if let firstLong = longIndices.first {
            improvements.append(.init(title: "Split long passages", detail: "One transcript section carries \(segmentWords[firstLong].count) words before the next break. Separating the claim from its support will make it easier to follow.", action: "State the point in one sentence, pause, then give one reason or example.", start: ordered[firstLong].start))
        }
        if repeated > 0 {
            improvements.append(.init(title: "Remove immediate repetition", detail: "The transcript contains \(repeated) immediately repeated word\(repeated == 1 ? "" : "s").", action: "Finish the sentence, pause, and restart only if the meaning needs to change."))
        }
        if let pace, pace > 180 {
            improvements.append(.init(title: "Give key points more space", detail: "The estimated pace was \(Int(pace.rounded())) words per minute.", action: "Pause after the main point before adding the explanation.", start: ordered.first?.start))
        }
        if improvements.isEmpty {
            improvements.append(.init(title: "Lead with the takeaway", detail: "The next refinement is structural rather than corrective.", action: "Open with the one sentence you want the listener to remember, then add one example.", start: ordered.first?.start))
        }
        let suggestions = Array(improvements.compactMap(\.action).prefix(3))
        return (resultMetrics, observations, Array(strengths.prefix(2)), Array(improvements.prefix(3)), suggestions)
    }

    private static func fillerCount(in words: [String], singles: Set<String>) -> Int {
        words.filter(singles.contains).count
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
