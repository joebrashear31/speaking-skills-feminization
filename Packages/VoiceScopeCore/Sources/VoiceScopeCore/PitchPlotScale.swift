import Foundation

/// Stable, quantized axes for the rolling camera overlay. The plot rectangle stays fixed;
/// only the tick values and sample positions change as time and pitch move.
public struct PitchPlotScale: Equatable, Sendable {
    public let timeStart: Double
    public let timeEnd: Double
    public let minimumHz: Double
    public let maximumHz: Double
    public let tickStepHz: Double

    public init(samples: [PitchSample], goal: PracticeGoal, endTime: Double, window: Double = 8) {
        let safeWindow = window.isFinite ? max(2, window) : 8
        let safeEnd = endTime.isFinite ? max(0, endTime) : 0
        let windowEnd = safeEnd
        let windowStart = safeEnd - safeWindow
        timeEnd = windowEnd
        timeStart = windowStart

        let recent = samples.lazy
            .filter { $0.time >= windowStart && $0.time <= windowEnd && $0.isAccepted }
            .compactMap(\.hertz)
        let observedMinimum = recent.min() ?? goal.minimumHz
        let observedMaximum = recent.max() ?? goal.maximumHz
        let requiredMinimum = max(60, min(goal.minimumHz, observedMinimum) - 12)
        let requiredMaximum = min(600, max(goal.maximumHz, observedMaximum) + 12)
        let requiredSpan = requiredMaximum - requiredMinimum
        let step = requiredSpan <= 75 ? 25.0 : requiredSpan <= 180 ? 50.0 : 100.0
        tickStepHz = step

        var lower = max(60, floor(requiredMinimum / step) * step)
        var upper = min(600, ceil(requiredMaximum / step) * step)
        let minimumSpan = step * 4
        if upper - lower < minimumSpan {
            let midpoint = (requiredMinimum + requiredMaximum) / 2
            lower = max(60, floor((midpoint - minimumSpan / 2) / step) * step)
            upper = min(600, lower + minimumSpan)
            if upper - lower < minimumSpan { lower = max(60, upper - minimumSpan) }
        }
        minimumHz = min(lower, min(goal.minimumHz, observedMinimum))
        maximumHz = max(upper, max(goal.maximumHz, observedMaximum))
    }

    public var yTicks: [Double] {
        guard tickStepHz > 0, maximumHz > minimumHz else { return [minimumHz, maximumHz] }
        var values = [minimumHz]
        var value = ceil(minimumHz / tickStepHz) * tickStepHz
        while value < maximumHz {
            if value > minimumHz { values.append(value) }
            value += tickStepHz
        }
        if values.last != maximumHz { values.append(maximumHz) }
        return values
    }

    public func normalizedX(for time: Double) -> Double {
        guard timeEnd > timeStart else { return 1 }
        return min(1, max(0, (time - timeStart) / (timeEnd - timeStart)))
    }

    public func normalizedY(for hertz: Double) -> Double {
        guard maximumHz > minimumHz else { return 0.5 }
        return min(1, max(0, 1 - (hertz - minimumHz) / (maximumHz - minimumHz)))
    }
}
