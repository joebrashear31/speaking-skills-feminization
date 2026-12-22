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

    func generate(focus: String, durationMinutes: Int, recent: [String]) async -> PracticeTopicResult {
        let opener = Self.nextOpener(avoiding: recent)
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *),
           let prompt = try? await FoundationTopicProvider.generate(focus: focus, durationMinutes: durationMinutes, opener: opener, recent: recent),
           !recent.contains(where: { $0.hasSuffix(prompt) }) {
            return PracticeTopicResult(prompt: opener + " " + prompt, source: "Apple Intelligence · on device")
        }
        #endif
        let angles = [
            "Set the scene. What happened next? How did you feel afterward?",
            "What detail stands out? Why does it matter to you? What might happen next?",
            "Tell it as if a friend were there. What would they notice? What would you want them to remember?"
        ]
        return PracticeTopicResult(prompt: opener + " " + (angles.randomElement() ?? angles[0]), source: "Built-in offline topic")
    }
}
