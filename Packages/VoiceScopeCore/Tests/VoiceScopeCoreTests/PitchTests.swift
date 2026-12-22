import XCTest
@testable import VoiceScopeCore

final class PitchTests: XCTestCase {
    func signal(_ hz: Double, rate: Double = 48000, harmonic: Bool = false) -> [Float] {
        let count = Int(rate * 0.08)
        return (0..<count).map { i -> Float in
            let p: Double = 2.0 * Double.pi * hz * Double(i) / rate
            let fundamental: Double = sin(p)
            if harmonic {
                let second: Double = 0.4 * sin(2.0 * p)
                let third: Double = 0.2 * sin(3.0 * p)
                return Float(0.15 * fundamental + second + third)
            }
            return Float(0.5 * fundamental)
        }
    }
    func testShortVoicedSyllableBetweenGaps() throws {
        for rate in [44100.0, 48000.0] {
            var samples = signal(120, rate: rate)
            let edge = samples.count / 4
            for i in samples.indices where i < edge || i >= samples.count - edge { samples[i] = 0 }
            let estimate = YINPitchDetector().detect(samples: samples, sampleRate: rate)
            XCTAssertEqual(try XCTUnwrap(estimate.hertz), 120, accuracy: 3)
        }
    }

    func testPeriodicFixturesAtActualRates() throws {
        let detector = YINPitchDetector()
        for rate in [44100.0, 48000.0] {
            for hz in [80.0, 120, 180, 220, 300, 440] {
                let estimate = detector.detect(samples: signal(hz, rate: rate), sampleRate: rate)
                let value = try XCTUnwrap(estimate.hertz, "Missing \(hz) at \(rate)")
                XCTAssertLessThan(abs(value - hz) / hz, 0.02)
            }
        }
    }
    func testConfiguredFrequencyBoundariesAreInclusive() throws {
        var detector = YINPitchDetector()
        detector.minimumHz = 100
        detector.maximumHz = 300
        for hz in [100.0, 300.0] {
            let value = try XCTUnwrap(detector.detect(samples: signal(hz), sampleRate: 48000).hertz)
            XCTAssertEqual(value, hz, accuracy: 3)
        }
    }
    func testHarmonicRichAndOctaveCases() throws {
        for hz in [80.0, 120, 180, 220, 300] {
            let result = YINPitchDetector().detect(samples: signal(hz, harmonic: true), sampleRate: 48000)
            XCTAssertLessThan(abs(try XCTUnwrap(result.hertz) - hz) / hz, 0.02)
        }
    }
    func testSilenceNoiseAndInvalidInput() {
        let detector = YINPitchDetector()
        XCTAssertNil(detector.detect(samples: .init(repeating: 0, count: 3840), sampleRate: 48000).hertz)
        XCTAssertNil(detector.detect(samples: .init(repeating: 0.5, count: 3840), sampleRate: 48000).hertz)
        XCTAssertNil(detector.detect(samples: [Float.nan], sampleRate: 48000).hertz)
        XCTAssertNil(detector.detect(samples: [], sampleRate: 0).hertz)
        var seed: UInt64 = 42
        let noise: [Float] = (0..<3840).map { _ in
            seed = seed &* 6364136223846793005 &+ 1
            return Float(Double(seed >> 33) / Double(UInt32.max) - 0.25)
        }
        XCTAssertNil(detector.detect(samples: noise, sampleRate: 48000).hertz)
    }
    func testSweepTracking() throws {
        for hz in stride(from: 85.0, through: 440, by: 17) {
            let rate = 48000.0
            let window = (0..<3840).map { i -> Float in
                let t = Double(i) / rate
                let phase: Double = hz * t + 15.0 * t * t
                return Float(0.5 * sin(2.0 * Double.pi * phase))
            }
            let value = try XCTUnwrap(YINPitchDetector().detect(samples: window, sampleRate: rate).hertz)
            XCTAssertLessThan(abs(value - (hz + 1.2)) / hz, 0.03)
        }
    }
    func testLevelIsDBFS() {
        let result = YINPitchDetector().detect(samples: signal(200), sampleRate: 48000)
        XCTAssertEqual(result.levelDBFS, -9.03, accuracy: 0.2)
    }
}

final class MetricsTests: XCTestCase {
    let goal = PracticeGoal(minimumHz: 170, maximumHz: 220)
    func frame(_ time: Double, _ duration: Double, _ hz: Double?) -> PitchSample {
        PitchSample(time: time, duration: duration, hertz: hz, confidence: hz == nil ? 0 : 0.99, levelDBFS: -20)
    }
    func testVariableSpacingAndUnvoicedGaps() throws {
        var frames = (0..<10).map { frame(Double($0) * 0.1, 0.1, 180) }
        frames += (0..<40).map { frame(2 + Double($0) * 0.025, 0.025, 250) }
        frames.append(frame(1, 0.1, nil))
        let m = MetricsCalculator.calculate(samples: frames, goal: goal, timelineDuration: 4)
        XCTAssertEqual(m.acceptedVoicedDuration, 2, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(m.targetOccupancy), 0.5, accuracy: 0.001)
        XCTAssertEqual(m.voicedCoverage, 0.5, accuracy: 0.001)
    }
    func testInsufficientDataAndNoStalePitch() {
        let m = MetricsCalculator.calculate(samples: [frame(0, 0.02, 180), frame(0.02, 0.02, nil)], goal: goal)
        XCTAssertNil(m.medianHz)
        XCTAssertNil(m.targetOccupancy)
        XCTAssertNotNil(m.insufficientDataReason)
    }
    func testOverlappingFramesNotDoubleCounted() {
        let m = MetricsCalculator.calculate(samples: [frame(0, 0.1, 180), frame(0.05, 0.1, nil)], goal: goal)
        XCTAssertEqual(m.acceptedVoicedDuration, 0.05, accuracy: 0.00001)
    }
    func testRoundTripAndRejectCorruption() throws {
        let samples = (0..<100).map { frame(Double($0) * 0.02, 0.02, 180) }
        let m = MetricsCalculator.calculate(samples: samples, goal: goal)
        let archive = PitchArchive(goal: goal, sampleRates: [48000], samples: samples, metrics: m)
        let data = try JSONEncoder().encode(archive)
        XCTAssertEqual(try JSONDecoder().decode(PitchArchive.self, from: data).validated(), archive)
        var invalid = archive
        invalid.schemaVersion = 500
        XCTAssertThrowsError(try invalid.validated())
        XCTAssertTrue(AnalysisExport.csv(archive).contains("pitch_hz"))
    }
    func testUnavailableModelFallback() async throws {
        let m = MetricsCalculator.calculate(samples: [], goal: goal)
        let report = try await DeterministicCoachingProvider().report(metrics: m, goal: goal, transcript: [])
        XCTAssertTrue(report.provider.contains("Deterministic"))
        XCTAssertEqual(report.suggestions.count, 3)
        XCTAssertFalse(report.limitations.isEmpty)
    }
    func testLegacyCoachingReportStillDecodes() throws {
        let json = Data(#"{"provider":"Legacy","summary":"Summary","observations":[],"suggestions":[],"limitations":[]}"#.utf8)
        let report = try JSONDecoder().decode(CoachingReport.self, from: json)
        XCTAssertEqual(report.provider, "Legacy")
        XCTAssertNil(report.communicationMetrics)
    }
    func testTranscriptProducesGroundedCommunicationFeedback() async throws {
        let transcript = [
            TranscriptSegment(start: 0, end: 8, originalText: "Um I I want to explain the decision and basically give every detail before the point."),
            TranscriptSegment(start: 8, end: 16, originalText: "The main point is that testing the idea first reduces risk.")
        ]
        let m = MetricsCalculator.calculate(samples: [], goal: goal, timelineDuration: 16)
        let report = try await DeterministicCoachingProvider().report(metrics: m, goal: goal, transcript: transcript)
        XCTAssertEqual(report.communicationMetrics?.wordCount, 27)
        XCTAssertFalse(report.improvements?.isEmpty ?? true)
        XCTAssertTrue(report.suggestions.contains { $0.contains("pause") || $0.contains("Pause") || $0.contains("point") })
    }
    func testRunningMetricsMatchFinalDurationWeighting() throws {
        var accumulator = LiveMetricsAccumulator()
        var samples = [PitchSample]()
        for i in 0..<500 {
            let hz: Double? = i % 5 == 0 ? nil : i % 2 == 0 ? 180 : 250
            let sample = frame(Double(i) * 0.02, 0.02, hz)
            samples.append(sample); accumulator.append(sample, goal: goal)
        }
        let live = accumulator.metrics(timelineDuration: 10)
        let final = MetricsCalculator.calculate(samples: samples, goal: goal, timelineDuration: 10)
        XCTAssertEqual(try XCTUnwrap(live.targetOccupancy), try XCTUnwrap(final.targetOccupancy), accuracy: 1e-8)
        XCTAssertEqual(live.voicedCoverage, final.voicedCoverage, accuracy: 1e-8)
        XCTAssertEqual(try XCTUnwrap(live.medianHz), try XCTUnwrap(final.medianHz), accuracy: 0.1)
    }
    func testGoalValidationAndLowConfidenceRejection() {
        XCTAssertFalse(PracticeGoal(minimumHz: 220, maximumHz: 170).isValid)
        XCTAssertFalse(PracticeGoal(consistencyGoal: 1.1).isValid)
        var sample = frame(0, 0.02, 180)
        sample.confidence = 0.2
        XCTAssertFalse(sample.isAccepted)
        let m = MetricsCalculator.calculate(samples: [sample], goal: goal)
        XCTAssertEqual(m.acceptedVoicedDuration, 0)
    }
}

final class PitchPlotScaleTests: XCTestCase {
    let goal = PracticeGoal(minimumHz: 170, maximumHz: 220)

    func sample(_ time: Double, _ hertz: Double?) -> PitchSample {
        PitchSample(time: time, duration: 0.02, hertz: hertz, confidence: hertz == nil ? 0 : 0.99, levelDBFS: -18)
    }

    func testRollingTimeWindowKeepsNowAtRightEdge() {
        let scale = PitchPlotScale(samples: [], goal: goal, endTime: 12, window: 8)
        XCTAssertEqual(scale.timeStart, 4)
        XCTAssertEqual(scale.timeEnd, 12)
        XCTAssertEqual(scale.normalizedX(for: 12), 1)
        XCTAssertEqual(scale.normalizedX(for: 8), 0.5)
        XCTAssertEqual(scale.normalizedX(for: 4), 0)
    }

    func testYAxisContainsGoalAndRecentPitchUsingStableTicks() {
        let scale = PitchPlotScale(samples: [sample(7.9, 305)], goal: goal, endTime: 8)
        XCTAssertLessThanOrEqual(scale.minimumHz, goal.minimumHz)
        XCTAssertGreaterThanOrEqual(scale.maximumHz, 305)
        XCTAssertTrue([25.0, 50.0, 100.0].contains(scale.tickStepHz))
        XCTAssertTrue(scale.yTicks.allSatisfy { $0 >= scale.minimumHz && $0 <= scale.maximumHz })
        XCTAssertLessThan(scale.normalizedY(for: 305), scale.normalizedY(for: 180))
    }

    func testSilenceAndOldSamplesDoNotDistortCurrentYAxis() {
        let baseline = PitchPlotScale(samples: [], goal: goal, endTime: 20)
        let scale = PitchPlotScale(samples: [sample(2, 500), sample(19, nil)], goal: goal, endTime: 20)
        XCTAssertEqual(scale.minimumHz, baseline.minimumHz)
        XCTAssertEqual(scale.maximumHz, baseline.maximumHz)
    }
}

final class MicrophoneLevelGateTests: XCTestCase {
    func testClassifiesRecordingLimitsInclusively() {
        XCTAssertEqual(MicrophoneLevelGate.classify(-51), .tooQuiet)
        XCTAssertEqual(MicrophoneLevelGate.classify(-50), .usable)
        XCTAssertEqual(MicrophoneLevelGate.classify(-18), .usable)
        XCTAssertEqual(MicrophoneLevelGate.classify(-1), .usable)
        XCTAssertEqual(MicrophoneLevelGate.classify(0), .tooLoud)
        XCTAssertEqual(MicrophoneLevelGate.classify(.nan), .tooQuiet)
    }
}
