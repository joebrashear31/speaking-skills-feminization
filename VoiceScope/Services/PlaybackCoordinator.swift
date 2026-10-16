import AVFoundation
import SwiftUI

@MainActor @Observable
final class PlaybackCoordinator {
    let player = AVPlayer()
    var time = 0.0
    var duration = 0.0
    var error: String?
    private var observer: Any?
    private var statusObservation: NSKeyValueObservation?

    func load(url: URL) async {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
            let asset = AVURLAsset(url: url)
            let value = try await asset.load(.duration)
            guard value.seconds.isFinite, value.seconds > 0 else { throw CocoaError(.fileReadCorruptFile) }
            duration = value.seconds
            let item = AVPlayerItem(asset: asset)
            player.replaceCurrentItem(with: item)
            statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
                if item.status == .failed {
                    let message = item.error?.localizedDescription ?? "Playback failed."
                    Task { @MainActor in self?.error = message }
                }
            }
            observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.03, preferredTimescale: 600), queue: .main) { [weak self] time in
                Task { @MainActor in if time.seconds.isFinite { self?.time = time.seconds } }
            }
        } catch { self.error = "Media is missing or unreadable: \(error.localizedDescription)" }
    }
    func seek(_ seconds: Double) {
        time = min(duration, max(0, seconds))
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func setRate(_ rate: Float) {
        if player.timeControlStatus == .playing { player.rate = rate }
        player.defaultRate = rate
    }
    func close() {
        player.pause()
        if let observer { player.removeTimeObserver(observer); self.observer = nil }
        statusObservation = nil
        player.replaceCurrentItem(with: nil)
    }
}
