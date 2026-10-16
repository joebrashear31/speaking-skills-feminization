@preconcurrency import AVFoundation

/// All append calls are serialized by CaptureCoordinator. Once finish begins, no more
/// buffers may be appended. Audio/video use the first audio PTS as one common origin.
final class MediaWriter: @unchecked Sendable {
    private let writer: AVAssetWriter
    private let audio: AVAssetWriterInput
    private let video: AVAssetWriterInput?
    private(set) var origin: CMTime?
    private(set) var duration = 0.0
    private(set) var droppedSamples = 0
    private(set) var failure: Error?

    init(url: URL, kind: AVFileType, audioSettings: [String: Any], videoSettings: [String: Any]?) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: kind)
        audio = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        audio.expectsMediaDataInRealTime = true
        guard writer.canAdd(audio) else { throw CaptureCoordinator.CaptureError.configuration }
        writer.add(audio)
        if let videoSettings {
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw CaptureCoordinator.CaptureError.configuration }
            writer.add(input); video = input
        } else { video = nil }
        guard writer.startWriting() else { throw writer.error ?? CaptureCoordinator.CaptureError.writer }
    }

    func append(_ sample: CMSampleBuffer, isAudio: Bool) {
        guard failure == nil, CMSampleBufferDataIsReady(sample) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sample)
        guard pts.isValid, pts.isNumeric else { droppedSamples += 1; return }
        if origin == nil, isAudio { origin = pts; writer.startSession(atSourceTime: pts) }
        guard let origin, CMTimeCompare(pts, origin) >= 0 else { droppedSamples += 1; return }
        let relative = CMTimeGetSeconds(pts - origin)
        let sampleDuration = CMTimeGetSeconds(CMSampleBufferGetDuration(sample))
        duration = max(duration, relative + (sampleDuration.isFinite ? max(0, sampleDuration) : 0))
        guard let input = isAudio ? audio : video, input.isReadyForMoreMediaData else { droppedSamples += 1; return }
        if !input.append(sample) { failure = writer.error ?? CaptureCoordinator.CaptureError.writer }
    }

    func noteDroppedSample() { droppedSamples += 1 }

    func finish(completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        guard origin != nil else { writer.cancelWriting(); completion(.failure(CaptureCoordinator.CaptureError.writer)); return }
        audio.markAsFinished(); video?.markAsFinished()
        writer.finishWriting { [self] in
            if writer.status == .completed, duration > 0 { completion(.success(())) }
            else { completion(.failure(writer.error ?? failure ?? CaptureCoordinator.CaptureError.writer)) }
        }
    }
}
