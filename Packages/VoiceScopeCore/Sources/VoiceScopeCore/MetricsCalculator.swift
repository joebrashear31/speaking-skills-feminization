import Foundation

public enum MetricsCalculator {
    public static func calculate(samples: [PitchSample], goal: PracticeGoal, timelineDuration: Double? = nil) -> SessionMetrics {
        let ordered = samples.filter { $0.time.isFinite && $0.time >= 0 && $0.duration.isFinite && $0.duration > 0 }.sorted { $0.time < $1.time }
        var voiced: [(hz: Double, weight: Double, confidence: Double)] = []
        var analyzed = 0.0
        for (i, frame) in ordered.enumerated() {
            let next = i + 1 < ordered.count ? ordered[i + 1].time : frame.time + frame.duration
            // Clip overlapping intervals and never fill missing capture/analysis intervals.
            let weight = max(0, min(frame.duration, next - frame.time, 0.1))
            analyzed += weight
            if frame.isAccepted, weight > 0, let hz = frame.hertz {
                voiced.append((hz, weight, frame.confidence))
            }
        }
        let voicedDuration = voiced.reduce(0) { $0 + $1.weight }
        let end = ordered.last.map { $0.time + $0.duration } ?? 0
        let duration = max(end, timelineDuration.flatMap { $0.isFinite ? max(0, $0) : nil } ?? 0)
        let coverage = duration > 0 ? min(1, voicedDuration / duration) : 0
        let sufficient = voicedDuration >= 1 && coverage >= 0.1
        let sorted = voiced.sorted { $0.hz < $1.hz }
        func quantile(_ q: Double) -> Double? {
            guard sufficient else { return nil }
            var accumulated = 0.0
            for value in sorted {
                accumulated += value.weight
                if accumulated >= q * voicedDuration { return value.hz }
            }
            return sorted.last?.hz
        }
        return SessionMetrics(
            medianHz: quantile(0.5), percentile10Hz: quantile(0.1), percentile90Hz: quantile(0.9),
            acceptedVoicedDuration: voicedDuration, analyzedDuration: analyzed, timelineDuration: duration,
            targetOccupancy: sufficient && goal.isValid ? voiced.filter { goal.contains($0.hz) }.reduce(0) { $0 + $1.weight } / voicedDuration : nil,
            voicedCoverage: coverage,
            meanConfidence: voicedDuration > 0 ? voiced.reduce(0) { $0 + $1.confidence * $1.weight } / voicedDuration : nil,
            acceptedFrames: voiced.count, totalFrames: ordered.count,
            insufficientDataReason: sufficient ? nil : "Record at least one second of accepted voiced pitch with at least 10% coverage.",
            algorithmVersion: YINPitchDetector.version
        )
    }
}
