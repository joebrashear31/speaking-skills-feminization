import Foundation
import VoiceScopeCore

struct AudioChunk: Sendable {
    let samples: [Float]
    let sampleRate: Double
    let time: Double
}

struct LivePitch: Sendable {
    let current: PitchSample
    let displayHz: Double?
    let rollingSamples: [PitchSample]
    let metrics: SessionMetrics
    let droppedBuffers: Int
    /// Normalized recent PCM magnitudes for the live waveform. Display-only; never persisted as an acoustic metric.
    let waveform: [Float]
    let rejectionReason: PitchRejectionReason?
}

/// A single worker plus a short FIFO preserves contiguous audio while bounding latency.
final class PitchAnalysisService: @unchecked Sendable {
    private let queue = DispatchQueue(label: "voicescope.pitch", qos: .userInitiated)
    private let lock = NSLock()
    private var pending = [AudioChunk]()
    private let maximumPendingChunks = 24
    private var working = false
    private var dropped = 0
    private var pcm = [Float]()
    private var pcmTime = 0.0
    private var rate = 0.0
    private var samples = [PitchSample]()
    private var rates = Set<Double>()
    private var goal = PracticeGoal()
    private var smoothed: Double?
    private var lastPublish = -1.0
    private var collecting = false
    private var accumulator = LiveMetricsAccumulator()
    private var waveform = [Float](repeating: 0, count: 36)
    private let detector: any PitchDetecting
    var onUpdate: (@Sendable (LivePitch) -> Void)?

    init(detector: any PitchDetecting = YINPitchDetector()) { self.detector = detector }
    func noteDroppedBuffer() { lock.lock(); dropped += 1; lock.unlock() }

    func reset(goal: PracticeGoal, collecting: Bool) {
        lock.lock(); pending.removeAll(keepingCapacity: true); lock.unlock()
        queue.async { [self] in
            self.goal = goal; self.collecting = collecting
            pcm.removeAll(keepingCapacity: true); samples.removeAll(keepingCapacity: true)
            rates.removeAll(); rate = 0; smoothed = nil; lastPublish = -1
            accumulator = LiveMetricsAccumulator()
            waveform = [Float](repeating: 0, count: 36)
            lock.lock(); dropped = 0; lock.unlock()
        }
    }

    func submit(_ chunk: AudioChunk) {
        lock.lock()
        pending.append(chunk)
        if pending.count > maximumPendingChunks {
            let overflow = pending.count - maximumPendingChunks
            pending.removeFirst(overflow)
            dropped += overflow
        }
        let launch = !working
        working = true
        lock.unlock()
        if launch { queue.async { self.drain() } }
    }

    private func takeNext() -> AudioChunk? {
        lock.lock(); defer { lock.unlock() }
        let next = pending.isEmpty ? nil : pending.removeFirst()
        if pending.isEmpty, next == nil { working = false }
        return next
    }

    private func drain() {
        // Process one chunk per turn so reset/finish commands cannot starve.
        guard let chunk = takeNext() else { return }
        consume(chunk)
        queue.async { self.drain() }
    }

    private func consume(_ chunk: AudioChunk) {
        guard chunk.sampleRate > 0, !chunk.samples.isEmpty else { return }
        rates.insert(chunk.sampleRate)
        let expected = pcmTime + Double(pcm.count) / max(1, rate)
        if rate != chunk.sampleRate || abs(chunk.time - expected) > 0.005 {
            // A dropped chunk or route change is a real discontinuity, not silence to interpolate.
            pcm.removeAll(keepingCapacity: true); pcmTime = chunk.time; rate = chunk.sampleRate; smoothed = nil
        }
        if pcm.isEmpty { pcmTime = chunk.time }
        pcm.append(contentsOf: chunk.samples)
        waveform = Self.waveformBins(from: chunk.samples, count: 36)
        let window = Int(rate * 0.08), hop = Int(rate * 0.02)
        guard window > 0, hop > 0 else { return }
        while pcm.count >= window {
            let estimate = detector.detect(samples: Array(pcm.prefix(window)), sampleRate: rate)
            // Center the analysis interval in its window; timestamps share media origin.
            let frame = PitchSample(time: max(0, pcmTime + 0.04), duration: 0.02, hertz: estimate.hertz, confidence: estimate.confidence, levelDBFS: estimate.levelDBFS)
            samples.append(frame)
            accumulator.append(frame, goal: goal)
            if let hz = frame.hertz {
                // Smooth only the number; archived values and statistics stay raw.
                if let previous = smoothed, abs(log2(hz / previous)) < 0.7 { smoothed = previous * 0.6 + hz * 0.4 }
                else { smoothed = hz }
            } else { smoothed = nil }
            if !collecting { samples.removeAll { $0.time < frame.time - 12 } }
            if frame.time - lastPublish >= 0.039 || lastPublish < 0 {
                lastPublish = frame.time
                let metric = accumulator.metrics(timelineDuration: frame.time + frame.duration)
                lock.lock(); let dropCount = dropped; lock.unlock()
                onUpdate?(LivePitch(current: frame, displayHz: smoothed, rollingSamples: Array(samples.suffix(601)), metrics: metric, droppedBuffers: dropCount, waveform: waveform, rejectionReason: estimate.rejectionReason))
            }
            pcm.removeFirst(hop); pcmTime += Double(hop) / rate
        }
    }

    private static func waveformBins(from samples: [Float], count: Int) -> [Float] {
        guard !samples.isEmpty, count > 0 else { return [] }
        let stride = max(1, samples.count / count)
        return (0..<count).map { bin in
            let lower = min(samples.count, bin * stride)
            let upper = min(samples.count, lower + stride)
            guard lower < upper else { return 0 }
            let mean = samples[lower..<upper].reduce(0.0) { $0 + abs($1) } / Float(upper - lower)
            return min(1, mean * 4)
        }
    }

    func finish(duration: Double, writerDrops: Int, completion: @escaping @Sendable (PitchArchive) -> Void) {
        // Capture is stopped before this call. Process the final pending chunk first.
        queue.async { [self] in
            lock.lock(); let final = pending; pending.removeAll(keepingCapacity: true); let dropCount = dropped; working = false; lock.unlock()
            for chunk in final { consume(chunk) }
            collecting = false
            completion(PitchArchive(goal: goal, sampleRates: rates.sorted(), droppedAnalysisBuffers: dropCount, droppedWriterSamples: writerDrops, samples: samples, metrics: MetricsCalculator.calculate(samples: samples, goal: goal, timelineDuration: duration)))
        }
    }
}
