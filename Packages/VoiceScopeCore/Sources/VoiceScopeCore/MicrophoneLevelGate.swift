import Foundation

public enum MicrophoneLevelRange: Equatable, Sendable {
    case tooQuiet
    case usable
    case tooLoud
}

public enum MicrophoneLevelGate {
    public static let minimumDBFS = -50.0
    public static let maximumDBFS = -1.0

    public static func classify(_ levelDBFS: Double) -> MicrophoneLevelRange {
        guard levelDBFS.isFinite else { return .tooQuiet }
        if levelDBFS < minimumDBFS { return .tooQuiet }
        if levelDBFS > maximumDBFS { return .tooLoud }
        return .usable
    }
}
