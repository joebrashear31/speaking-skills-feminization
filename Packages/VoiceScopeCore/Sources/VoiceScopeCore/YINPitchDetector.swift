import Foundation

public protocol PitchDetecting: Sendable {
    func detect(samples: [Float], sampleRate: Double) -> PitchEstimate
}

public struct PitchEstimate: Equatable, Sendable {
    public var hertz: Double?
    public var confidence: Double
    public var levelDBFS: Double
    public var rejectionReason: PitchRejectionReason?

    public init(hertz: Double?, confidence: Double, levelDBFS: Double, rejectionReason: PitchRejectionReason? = nil) {
        self.hertz = hertz
        self.confidence = confidence
        self.levelDBFS = levelDBFS
        self.rejectionReason = rejectionReason
    }
}

public enum PitchRejectionReason: String, Equatable, Sendable {
    case invalidInput, tooQuiet, insufficientWindow, noPeriodicCandidate, lowConfidence, outsideAnalysisRange
}

public struct YINPitchDetector: PitchDetecting {
    public static let version = "yin-1.1"
    public var minimumHz: Double = 60
    public var maximumHz: Double = 600
    public var silenceThresholdDBFS: Double = -55
    public var threshold: Double = 0.15
    public init() {}

    public func detect(samples: [Float], sampleRate: Double) -> PitchEstimate {
        guard sampleRate.isFinite, sampleRate >= 8000, !samples.isEmpty,
              samples.allSatisfy({ $0.isFinite }) else {
            return PitchEstimate(hertz: nil, confidence: 0, levelDBFS: -120, rejectionReason: .invalidInput)
        }
        let mean = samples.reduce(0.0) { $0 + Double($1) } / Double(samples.count)
        let energy = samples.reduce(0.0) { $0 + pow(Double($1) - mean, 2) } / Double(samples.count)
        let level = max(-120, 10 * log10(max(energy, 1e-12)))
        guard level > silenceThresholdDBFS else { return PitchEstimate(hertz: nil, confidence: 0, levelDBFS: level, rejectionReason: .tooQuiet) }

        // Box-filter decimation bounds YIN CPU cost. Actual rate remains explicit.
        let factor = max(1, Int(sampleRate / 12000))
        let rate = sampleRate / Double(factor)
        var signal = [Double]()
        signal.reserveCapacity(samples.count / factor)
        for i in stride(from: 0, through: samples.count - factor, by: factor) {
            var sum = 0.0
            for j in 0..<factor { sum += Double(samples[i + j]) - mean }
            signal.append(sum / Double(factor))
        }
        // Ceil the shortest lag and floor the longest lag so every candidate is
        // inside the configured frequency domain. Both boundary lags are valid.
        let low = max(2, Int(ceil(rate / maximumHz)))
        let high = min(Int(floor(rate / minimumHz)), signal.count / 2 - 1)
        guard high >= low else { return PitchEstimate(hertz: nil, confidence: 0, levelDBFS: level, rejectionReason: .insufficientWindow) }
        let comparisonCount = signal.count - high
        var difference = [Double](repeating: 0, count: high + 1)
        for lag in 1...high {
            var sum = 0.0
            for i in 0..<comparisonCount {
                let delta = signal[i] - signal[i + lag]
                sum += delta * delta
            }
            difference[lag] = sum
        }
        var normalized = [Double](repeating: 1, count: high + 1)
        var runningSum = 0.0
        for lag in 1...high {
            runningSum += difference[lag]
            normalized[lag] = runningSum > 0 ? difference[lag] * Double(lag) / runningSum : 1
        }
        // First sufficiently periodic local minimum resists selecting integer multiples.
        var candidate: Int?
        var lag = low
        while lag <= high {
            if normalized[lag] < threshold {
                while lag + 1 <= high && normalized[lag + 1] < normalized[lag] { lag += 1 }
                candidate = lag
                break
            }
            lag += 1
        }
        guard let tau = candidate else {
            // Short syllables can be masked by transitions at either edge.
            // Retry once at the same timestamp, preserving full-window mic level.
            if Double(samples.count) >= sampleRate * 0.075 {
                let half = Int(sampleRate * 0.020)
                let center = samples.count / 2
                var retry = detect(samples: Array(samples[(center-half)..<(center+half)]), sampleRate: sampleRate)
                if retry.hertz != nil {
                    retry.levelDBFS = level
                    return retry
                }
            }
            return PitchEstimate(hertz: nil, confidence: 0, levelDBFS: level, rejectionReason: .noPeriodicCandidate)
        }
        let confidence = max(0, min(1, 1 - normalized[tau]))
        var refined = Double(tau)
        if tau > 1 && tau < high {
            let a = normalized[tau - 1], b = normalized[tau], c = normalized[tau + 1]
            let denominator = 2 * (2 * b - c - a)
            if abs(denominator) > 1e-12 { refined += (c - a) / denominator }
        }
        let hz = rate / refined
        guard confidence >= 0.85 else { return PitchEstimate(hertz: nil, confidence: confidence, levelDBFS: level, rejectionReason: .lowConfidence) }
        guard hz >= minimumHz * 0.995, hz <= maximumHz * 1.005 else {
            return PitchEstimate(hertz: nil, confidence: confidence, levelDBFS: level, rejectionReason: .outsideAnalysisRange)
        }
        return PitchEstimate(hertz: min(maximumHz, max(minimumHz, hz)), confidence: confidence, levelDBFS: level)
    }
}
