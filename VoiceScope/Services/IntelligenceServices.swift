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
    func generate(focus: String, durationMinutes: Int) async -> PracticeTopicResult {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *),
           let prompt = try? await FoundationTopicProvider.generate(focus: focus, durationMinutes: durationMinutes) {
            return PracticeTopicResult(prompt: prompt, source: "Apple Intelligence · on device")
        }
        #endif
        return PracticeTopicResult(
            prompt: Self.fallbackPrompt(focus: focus, durationMinutes: durationMinutes),
            source: "Built-in offline topic"
        )
    }

    private static func fallbackPrompt(focus _: String, durationMinutes: Int) -> String {
        let subjects = [
            "a meal you really enjoy",
            "a place where you feel comfortable",
            "something that made you smile recently",
            "a movie, show, or book you like",
            "what you enjoy doing on a free day",
            "a favorite memory from a trip or day out",
            "a small part of your daily routine",
            "your favorite time of year"
        ]
        let angles = [
            "What do you like about it? When did you first notice or experience it? What is one story you remember about it?",
            "Describe it in your own words. How does it make you feel? What would you tell a friend about it?",
            "What does it look, sound, or feel like? Why is it memorable to you? Has your opinion of it changed over time?"
        ]
        let subject = subjects.randomElement() ?? subjects[0]
        let angle = angles.randomElement() ?? angles[0]
        return "Talk for about \(durationMinutes) minute\(durationMinutes == 1 ? "" : "s") about \(subject). \(angle)"
    }
}
