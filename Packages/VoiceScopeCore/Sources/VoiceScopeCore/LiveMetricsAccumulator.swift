import Foundation

/// Bounded-memory running metrics. Quantiles are approximated to 0.1 Hz for live UI;
/// the finalized archive always uses exact duration-weighted MetricsCalculator values.
public struct LiveMetricsAccumulator: Sendable {
    private var histogram = [Double](repeating: 0, count: 5401)
    private var voiced = 0.0
    private var analyzed = 0.0
    private var inTarget = 0.0
    private var confidenceSum = 0.0
    private var accepted = 0
    private var total = 0
    public init() {}
    public mutating func append(_ sample: PitchSample, goal: PracticeGoal) {
        total += 1
        guard sample.duration.isFinite, sample.duration > 0 else { return }
        let weight = min(0.1, sample.duration)
        analyzed += weight
        guard sample.isAccepted, let hz = sample.hertz else { return }
        voiced += weight; accepted += 1; confidenceSum += sample.confidence * weight
        if goal.contains(hz) { inTarget += weight }
        let bin = min(5400, max(0, Int(((hz - 60) * 10).rounded())))
        histogram[bin] += weight
    }
    public func metrics(timelineDuration: Double) -> SessionMetrics {
        let duration = max(0, timelineDuration)
        let coverage = duration > 0 ? min(1, voiced / duration) : 0
        let sufficient = voiced >= 1 && coverage >= 0.1
        func quantile(_ q: Double) -> Double? {
            guard sufficient else { return nil }
            var sum = 0.0
            for (bin, weight) in histogram.enumerated() {
                sum += weight
                if sum >= voiced * q { return 60 + Double(bin) / 10 }
            }
            return nil
        }
        return SessionMetrics(medianHz: quantile(0.5), percentile10Hz: quantile(0.1), percentile90Hz: quantile(0.9), acceptedVoicedDuration: voiced, analyzedDuration: analyzed, timelineDuration: duration, targetOccupancy: sufficient ? inTarget / voiced : nil, voicedCoverage: coverage, meanConfidence: voiced > 0 ? confidenceSum / voiced : nil, acceptedFrames: accepted, totalFrames: total, insufficientDataReason: sufficient ? nil : "Not enough voiced data yet. Speak comfortably for at least one second.", algorithmVersion: YINPitchDetector.version)
    }
}
