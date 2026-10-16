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
    case sdkUnavailable, unsupported, missingAssets
    var errorDescription: String? {
        switch self {
        case .sdkUnavailable: "On-device transcription requires the Xcode 27 shipping build. Recording and pitch analysis remain available."
        case .unsupported: "On-device transcription is unavailable for this device or language."
        case .missingAssets: "Speech model assets are not installed. Connect to the internet and retry to download them from Apple."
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
