@preconcurrency import AVFoundation
@preconcurrency import CoreMedia
import UIKit
import VoiceScopeCore

protocol CaptureCoordinating: AnyObject {
    func prepare(video: Bool) async throws
    func start(_ draft: RecordingDraft) async throws
    func stop() async throws -> CaptureResult
    func shutdown()
}

final class CaptureCoordinator: NSObject, CaptureCoordinating, @unchecked Sendable {
    let session = AVCaptureSession()
    let analysis = PitchAnalysisService()
    private let queue = DispatchQueue(label: "voicescope.capture", qos: .userInitiated)
    private let conversionQueue = DispatchQueue(label: "voicescope.pcm", qos: .userInitiated)
    private let conversionLock = NSLock()
    private var converting = false
    private var audioOutput = AVCaptureAudioDataOutput()
    private var videoOutput = AVCaptureVideoDataOutput()
    private var configured = false
    private var videoEnabled = false
    private var writer: MediaWriter?
    private var previewPTS: CMTime?
    private var draft: RecordingDraft?
    private var recordingCondition = "Not recorded"
    private var observers = [NSObjectProtocol]()
    /// Retained immutable capture buffer crosses once to the sole conversion worker.
    private struct RetainedAudioBuffer: @unchecked Sendable { let value: CMSampleBuffer }
    var onInterruption: (@Sendable (String) -> Void)?
    var onFailure: (@Sendable (String) -> Void)?

    override init() {
        super.init()
        observers.append(NotificationCenter.default.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] _ in
            self?.onInterruption?("Capture was interrupted. Your recording will be finalized if possible.")
        })
        observers.append(NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] note in
            let error = note.userInfo?[AVCaptureSessionErrorKey] as? Error
            self?.onInterruption?(error?.localizedDescription ?? "Capture stopped unexpectedly.")
        })
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil) { [weak self] _ in
            self?.onInterruption?("The audio route changed. Start a new recording after checking your microphone.")
        })
    }
    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func prepare(video: Bool) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw CaptureError.microphonePermission }
        if video { guard await AVCaptureDevice.requestAccess(for: .video) else { throw CaptureError.cameraPermission } }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    guard self.draft == nil else { throw CaptureError.busy }
                    let audio = AVAudioSession.sharedInstance()
                    try audio.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetooth])
                    try audio.setPreferredSampleRate(48000)
                    try audio.setPreferredIOBufferDuration(0.01)
                    try audio.setActive(true)
                    if !self.configured || self.videoEnabled != video {
                        if self.session.isRunning { self.session.stopRunning() }
                        try self.configure(video: video)
                    }
                    self.previewPTS = nil
                    self.analysis.reset(goal: PracticeGoal(), collecting: false)
                    if !self.session.isRunning { self.session.startRunning() }
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    private func configure(video: Bool) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
        configured = false
        session.sessionPreset = video && session.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high
        guard let mic = AVCaptureDevice.default(for: .audio) else { throw CaptureError.noMicrophone }
        let micInput = try AVCaptureDeviceInput(device: mic)
        guard session.canAddInput(micInput) else { throw CaptureError.configuration }
        session.addInput(micInput)
        audioOutput = AVCaptureAudioDataOutput()
        guard session.canAddOutput(audioOutput) else { throw CaptureError.configuration }
        session.addOutput(audioOutput)
        audioOutput.setSampleBufferDelegate(self, queue: queue)
        if video {
            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) else { throw CaptureError.noCamera }
            let input = try AVCaptureDeviceInput(device: camera)
            guard session.canAddInput(input) else { throw CaptureError.configuration }
            session.addInput(input)
            if camera.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }) {
                try camera.lockForConfiguration()
                camera.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
                camera.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
                camera.unlockForConfiguration()
            }
            videoOutput = AVCaptureVideoDataOutput()
            videoOutput.alwaysDiscardsLateVideoFrames = true
            guard session.canAddOutput(videoOutput) else { throw CaptureError.configuration }
            session.addOutput(videoOutput)
            videoOutput.setSampleBufferDelegate(self, queue: queue)
            if let connection = videoOutput.connection(with: .video) {
                if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
                if connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = false
                }
            }
        }
        videoEnabled = video; configured = true
    }

    func updateGoal(_ goal: PracticeGoal) {
        queue.async { if self.draft == nil { self.previewPTS = nil; self.analysis.reset(goal: goal, collecting: false) } }
    }

    func start(_ draft: RecordingDraft) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    guard self.configured, self.session.isRunning, self.draft == nil else { throw CaptureError.busy }
                    let type: AVFileType = draft.kind == .video ? .mov : .m4a
                    let audioSettings = self.audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: type) ?? [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128000]
                    var videoSettings: [String: Any]?
                    if draft.kind == .video {
                        guard self.videoEnabled, let settings = self.videoOutput.recommendedVideoSettingsForAssetWriter(writingTo: .mov) else { throw CaptureError.configuration }
                        videoSettings = settings
                    }
                    self.writer = try MediaWriter(url: draft.temporaryURL, kind: type, audioSettings: audioSettings, videoSettings: videoSettings)
                    self.draft = draft
                    self.recordingCondition = AVAudioSession.sharedInstance().currentRoute.inputs.map(\.portName).joined(separator: ", ")
                    // Barrier excludes conversion buffers from the preceding preview epoch.
                    self.conversionQueue.sync { self.analysis.reset(goal: draft.goal, collecting: true) }
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    func stop() async throws -> CaptureResult {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard let writer = self.writer, let draft = self.draft else { continuation.resume(throwing: CaptureError.noRecording); return }
                let duration = writer.duration
                let warning = writer.failure?.localizedDescription
                let recordingCondition = self.recordingCondition
                self.draft = nil; self.writer = nil
                if self.session.isRunning { self.session.stopRunning() }
                self.previewPTS = nil
                let drops = writer.droppedSamples
                self.conversionQueue.async {
                    self.analysis.finish(duration: duration, writerDrops: drops) { archive in
                        writer.finish { result in
                            switch result {
                            case .success:
                                continuation.resume(returning: CaptureResult(draft: draft, duration: duration, archive: archive, warning: warning, recordingCondition: recordingCondition))
                            case .failure(let error): continuation.resume(throwing: error)
                            }
                        }
                    }
                }
            }
        }
    }

    func shutdown() {
        queue.async {
            guard self.draft == nil else { return }
            if self.session.isRunning { self.session.stopRunning() }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    enum CaptureError: LocalizedError {
        case microphonePermission, cameraPermission, noMicrophone, noCamera, configuration, writer, noRecording, busy
        var errorDescription: String? {
            switch self {
            case .microphonePermission: "Microphone access is off. Enable it in iPhone Settings to see pitch and record."
            case .cameraPermission: "Camera access is off. Enable it in iPhone Settings or choose audio mode."
            case .noMicrophone: "No microphone is available."
            case .noCamera: "No front camera is available. Choose audio mode."
            case .configuration: "This capture configuration is unsupported on the current device."
            case .writer: "The recording could not be finalized. Its temporary file has been kept for recovery."
            case .noRecording: "There is no active recording."
            case .busy: "Capture is not ready. Open the microphone before recording."
            }
        }
    }
}

extension CaptureCoordinator: AVCaptureAudioDataOutputSampleBufferDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard session.isRunning, CMSampleBufferDataIsReady(sampleBuffer) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let isAudio = output === audioOutput
        if let writer, draft != nil {
            writer.append(sampleBuffer, isAudio: isAudio)
            if let failure = writer.failure { onInterruption?(failure.localizedDescription) }
        }
        guard isAudio else { return }
        if previewPTS == nil { previewPTS = pts }
        let origin = draft != nil ? writer?.origin : previewPTS
        guard let origin else { return }
        let time = CMTimeGetSeconds(pts - origin)
        guard time.isFinite, time >= 0 else { return }
        conversionLock.lock()
        if converting { analysis.noteDroppedBuffer(); conversionLock.unlock(); return }
        converting = true; conversionLock.unlock()
        let retained = RetainedAudioBuffer(value: sampleBuffer)
        conversionQueue.async {
            defer { self.conversionLock.lock(); self.converting = false; self.conversionLock.unlock() }
            do {
                let pcm = try PCMConverter.mono(retained.value)
                self.analysis.submit(AudioChunk(samples: pcm.samples, sampleRate: pcm.rate, time: time))
            } catch { self.onFailure?(error.localizedDescription) }
        }
    }
    func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        writer?.noteDroppedSample()
    }
}
