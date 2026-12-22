import Foundation
import VoiceScopeCore

protocol Transcribing: Sendable {
    func transcribe(url: URL) async throws -> [TranscriptSegment]
}

actor TranscriptionService: Transcribing {
    func transcribe(url: URL) async throws -> [TranscriptSegment] {
        try Task.checkCancellation()
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { return try await OnDeviceTranscriber.transcribe(url: url) }
        throw TranscriptionError.sdkUnavailable
        #else
        throw TranscriptionError.sdkUnavailable
        #endif
    }
}

enum TranscriptionError: LocalizedError {
    case sdkUnavailable, unsupported, missingAssets, missingAudioTrack, audioExtractionFailed, emptyTranscript
    var errorDescription: String? {
        switch self {
        case .sdkUnavailable: "On-device transcription requires the Xcode 27 shipping build. Recording and pitch analysis remain available."
        case .unsupported: "On-device transcription is unavailable for this device or language."
        case .missingAssets: "Speech model assets are not installed. Connect to the internet and retry to download them from Apple."
        case .missingAudioTrack: "This recording does not contain an audio track to transcribe."
        case .audioExtractionFailed: "The recording's audio could not be prepared for transcription."
        case .emptyTranscript: "No speech was recognized in this recording. Try again if the recording contains audible speech."
        }
    }
}

actor CoachingService {
    private let fallback: any CoachingProvider = DeterministicCoachingProvider()
    func report(metrics: SessionMetrics, goal: PracticeGoal, transcript: [TranscriptSegment]) async -> CoachingReport {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), let report = try? await FoundationCoachingProvider().report(metrics: metrics, goal: goal, transcript: transcript) { return report }
        #endif
        // The fallback cannot fail; retain a final safe report if a future provider changes that.
        do { return try await fallback.report(metrics: metrics, goal: goal, transcript: transcript) }
        catch {
            return CoachingReport(provider: "Deterministic", summary: "Keep practice comfortable.", observations: [], suggestions: ["Take a break and try a short phrase later.", "Use your playback to reflect on your own goals."], limitations: ["A detailed report could not be generated."])
        }
    }
}

struct PracticeTopicResult: Sendable {
    let prompt: String
    let source: String
}

actor PracticeTopicService {
    static let openers = [
        "How did your day unfold?",
        "What was the highlight of your week?",
        "What made you light up recently?",
        "What did you learn that surprised you?",
        "What are you working on improving?",
        "Tell a story about a challenge you faced.",
        "When did someone change your perspective?",
        "What small win are you proud of?",
        "Describe a conversation that stayed with you.",
        "What are you looking forward to?",
        "When did a plan go sideways?",
        "What would you love to teach a friend?"
    ]

    static func nextOpener(avoiding recent: [String]) -> String {
        let options = openers.filter { opener in
            !recent.prefix(11).contains { $0.hasPrefix(opener) }
        }
        return options.randomElement() ?? openers[0]
    }

    static func isSingleQuestion(_ value: String) -> Bool {
        let words = value.lowercased().split(whereSeparator: \.isWhitespace)
        return (3...12).contains(words.count) && value.count <= 90 && value.last == "?"
            && value.dropLast().rangeOfCharacter(from: CharacterSet(charactersIn: "?!.,:;•&").union(.newlines)) == nil
            && !words.contains("and") && !words.contains("or")
    }

    static func shortIdea(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 90, value.split(whereSeparator: \.isWhitespace).count <= 12,
              value.dropLast().rangeOfCharacter(from: CharacterSet(charactersIn: "?!;•").union(.newlines)) == nil,
              !value.contains(". ") else { return nil }
        return value
    }

    static func subjectWords(_ text: String) -> [String] {
        let ignored: Set<String> = [
            "a", "an", "the", "of", "on", "in", "at", "for", "to", "from", "with", "and", "or", "about",
            "i", "me", "my", "we", "our", "you", "your", "it", "this", "that", "is", "are", "was", "were",
            "what", "why", "how", "when", "where", "who", "do", "did", "does", "can", "could", "would",
            "please", "want", "talk", "discuss", "tell", "ask", "question", "topic", "idea", "first", "last"
        ]
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        var seen = Set<String>()
        return words.filter { !ignored.contains($0) && seen.insert($0).inserted }
    }

    static func accepts(_ question: String, idea: String?, recent: [String]) -> Bool {
        guard isSingleQuestion(question),
              !recent.contains(where: { $0.localizedCaseInsensitiveContains(question) }) else { return false }
        guard let idea else { return true }
        let subject = subjectWords(idea)
        let matches = Set(subject).intersection(subjectWords(question))
        return !subject.isEmpty && matches.count >= min(3, subject.count)
            && question.caseInsensitiveCompare(idea) != .orderedSame
    }

    func generate(focus: String, recent: [String], idea: String? = nil) async -> PracticeTopicResult {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            for attempt in 0..<(idea == nil ? 1 : 2) {
                guard !Task.isCancelled,
                      let prompt = try? await FoundationTopicProvider.generate(
                        focus: focus, recent: recent, idea: idea, retry: attempt > 0
                      ) else { break }
                if Self.accepts(prompt, idea: idea, recent: recent) {
                    return PracticeTopicResult(prompt: prompt, source: "Apple Intelligence · on device")
                }
            }
        }
        #endif
        if let idea {
            return PracticeTopicResult(prompt: idea, source: "Your idea · no AI suggestion")
        }
        return PracticeTopicResult(prompt: Self.nextOpener(avoiding: recent), source: "Built-in offline topic")
    }
}
