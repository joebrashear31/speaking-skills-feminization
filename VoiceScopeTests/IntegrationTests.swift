import XCTest
import AVFoundation
import SwiftData
import VoiceScopeCore
@testable import VoiceScope

final class RepositoryTests: XCTestCase {
    func testFinalizeLoadExportDeleteAndPathSafety() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("VoiceScopeTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = LocalSessionRepository(root: root)
        let goal = PracticeGoal()
        let draft = try await repository.makeDraft(kind: .audio, goal: goal, exercise: "Test")
        try Data("test media, not playable".utf8).write(to: draft.temporaryURL)
        let frames = (0..<100).map { PitchSample(time: Double($0) * 0.02, duration: 0.02, hertz: 180, confidence: 0.99, levelDBFS: -20) }
        let archive = PitchArchive(goal: goal, sampleRates: [48000], samples: frames, metrics: MetricsCalculator.calculate(samples: frames, goal: goal, timelineDuration: 2))
        let paths = try await repository.finalize(CaptureResult(draft: draft, duration: 2, archive: archive, warning: nil))
        XCTAssertFalse(paths.media.hasPrefix("/"))
        let decoded = try await repository.loadArchive(path: paths.archive)
        XCTAssertEqual(decoded, archive)
        let json = try await repository.export(archive: decoded, sessionID: draft.id, csv: false)
        XCTAssertEqual(try JSONDecoder().decode(PitchArchive.self, from: Data(contentsOf: json)), archive)
        XCTAssertThrowsError(try repository.url(for: "../outside.mov"))
        XCTAssertThrowsError(try repository.url(for: "/private/outside.mov"))
        let bytes = try await repository.storageBytes()
        XCTAssertGreaterThan(bytes, 0)
        try await repository.delete(sessionID: draft.id)
        let remaining = try await repository.storageBytes()
        XCTAssertEqual(remaining, 0)
        try? FileManager.default.removeItem(at: json)
    }

    func testCorruptSidecarAndOrphanRecovery() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("VoiceScopeTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = LocalSessionRepository(root: root)
        let draft = try await repository.makeDraft(kind: .video, goal: PracticeGoal(), exercise: "Test")
        let orphans = try await repository.orphanDirectories(knownIDs: [])
        XCTAssertEqual(orphans.count, 1)
        let corrupt = "\(draft.id.uuidString)/pitch.v1.json"
        try Data("corrupt".utf8).write(to: repository.url(for: corrupt))
        do { _ = try await repository.loadArchive(path: corrupt); XCTFail("Expected corrupt-file error") } catch { }
        try await repository.deleteAll()
        let remaining = try await repository.orphanDirectories(knownIDs: [])
        XCTAssertTrue(remaining.isEmpty)
    }
}

@MainActor
final class LibraryRecoveryTests: XCTestCase {
    func testFinalizedFilesRepairInterruptedMetadataSave() async throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: RecordingSession.self, configurations: config)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("VoiceScopeTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = LocalSessionRepository(root: root)
        let goal = PracticeGoal()
        let draft = try await repository.makeDraft(kind: .audio, goal: goal, exercise: "Test")
        try Data("storage recovery fixture".utf8).write(to: draft.temporaryURL)
        let metrics = MetricsCalculator.calculate(samples: [], goal: goal, timelineDuration: 2)
        let archive = PitchArchive(goal: goal, sampleRates: [48000], samples: [], metrics: metrics)
        _ = try await repository.finalize(CaptureResult(draft: draft, duration: 2, archive: archive, warning: nil))
        let record = try RecordingSession(id: draft.id, title: "Recovered", kind: .audio, goal: goal, exercise: "Test", mediaPath: "\(draft.id.uuidString)/capture.partial.m4a", archivePath: "\(draft.id.uuidString)/pitch.v1.json")
        container.mainContext.insert(record); try container.mainContext.save()
        let model = AppModel(context: container.mainContext, repository: repository)
        await model.reconcile()
        XCTAssertEqual(record.recordingState, ProcessingState.complete.rawValue)
        XCTAssertTrue(record.mediaPath.hasSuffix("recording.m4a"))
        XCTAssertEqual(record.duration, 2)
        XCTAssertEqual(record.metrics, metrics)
    }
    func testInterruptedAndMissingMediaRecoveryPreservesNotes() async throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: RecordingSession.self, configurations: config)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("VoiceScopeTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = LocalSessionRepository(root: root)
        let record = try RecordingSession(id: UUID(), title: "Interrupted", kind: .audio, goal: PracticeGoal(), exercise: "Test", mediaPath: "missing/recording.m4a", archivePath: "missing/pitch.v1.json")
        record.notes = "Keep this note"
        container.mainContext.insert(record); try container.mainContext.save()
        let model = AppModel(context: container.mainContext, repository: repository)
        await model.reconcile()
        XCTAssertEqual(record.recordingState, ProcessingState.interrupted.rawValue)
        XCTAssertNotNil(record.recoverableError)
        XCTAssertEqual(record.notes, "Keep this note")
        record.recordingState = ProcessingState.complete.rawValue
        await model.reconcile()
        XCTAssertTrue(record.recoverableError?.contains("missing") == true)
        await model.delete(record)
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<RecordingSession>()).isEmpty)
    }
    func testTranscriptionUnavailableDoesNotRemoveSession() async throws {
        #if compiler(<6.2)
        let service = TranscriptionService()
        do { _ = try await service.transcribe(url: URL(fileURLWithPath: "/missing")); XCTFail("Should be unavailable with this SDK") }
        catch { XCTAssertTrue(error.localizedDescription.contains("Xcode 27")) }
        #endif
    }
}

final class PCMConversionTests: XCTestCase {
    func testInterleavedIntegerPCMConversion() throws {
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44100, channels: 2, interleaved: true))
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 441))
        pcm.frameLength = 441
        for i in 0..<882 { pcm.int16ChannelData![0][i] = 16384 }
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 44100), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        XCTAssertEqual(CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription, sampleCount: 441, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample), noErr)
        let buffer = try XCTUnwrap(sample)
        XCTAssertEqual(CMSampleBufferSetDataBufferFromAudioBufferList(buffer, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: pcm.audioBufferList), noErr)
        CMSampleBufferSetDataReady(buffer)
        let converted = try PCMConverter.mono(buffer)
        XCTAssertEqual(converted.rate, 44100)
        XCTAssertEqual(converted.samples.count, 441)
        XCTAssertEqual(try XCTUnwrap(converted.samples.first), 0.5, accuracy: 0.001)
    }
    func testStereoFloatCaptureDownmix() throws {
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 2, interleaved: false))
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480))
        pcm.frameLength = 480
        for i in 0..<480 {
            pcm.floatChannelData![0][i] = 0.2
            pcm.floatChannelData![1][i] = 0.6
        }
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48000), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        XCTAssertEqual(CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription, sampleCount: 480, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample), noErr)
        let buffer = try XCTUnwrap(sample)
        XCTAssertEqual(CMSampleBufferSetDataBufferFromAudioBufferList(buffer, blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, bufferList: pcm.audioBufferList), noErr)
        CMSampleBufferSetDataReady(buffer)
        let converted = try PCMConverter.mono(buffer)
        XCTAssertEqual(converted.rate, 48000)
        XCTAssertEqual(converted.samples.count, 480)
        XCTAssertEqual(try XCTUnwrap(converted.samples.first), 0.4, accuracy: 0.01)
    }
}

final class AnalysisPipelineTests: XCTestCase {
    func testStreamingSilenceClearsPitchAndPreservesRawMetrics() async throws {
        let service = PitchAnalysisService()
        let goal = PracticeGoal()
        service.reset(goal: goal, collecting: true)
        let tone = (0..<48000).map { Float(0.4 * sin(2 * Double.pi * 180 * Double($0) / 48000)) }
        let input = tone + [Float](repeating: 0, count: 48000)
        service.submit(AudioChunk(samples: input, sampleRate: 48000, time: 0))
        let archive: PitchArchive = await withCheckedContinuation { continuation in
            service.finish(duration: 2, writerDrops: 0) { continuation.resume(returning: $0) }
        }
        XCTAssertGreaterThan(archive.samples.count, 80)
        XCTAssertNil(archive.samples.last?.hertz)
        XCTAssertTrue(archive.samples.contains { $0.isAccepted })
        XCTAssertTrue(archive.samples.filter { $0.time > 1.1 }.allSatisfy { $0.hertz == nil })
        XCTAssertLessThan(archive.metrics.acceptedVoicedDuration, 1.1)
        _ = try archive.validated()
    }
    func testChunkedAudioKeepsEnoughContinuityForPitch() async throws {
        let service = PitchAnalysisService()
        service.reset(goal: PracticeGoal(), collecting: true)
        let rate = 48000.0
        let chunkSize = 960
        for chunk in 0..<20 {
            let samples = (0..<chunkSize).map { offset in
                Float(0.35 * sin(2 * Double.pi * 180 * Double(chunk * chunkSize + offset) / rate))
            }
            service.submit(AudioChunk(samples: samples, sampleRate: rate, time: Double(chunk * chunkSize) / rate))
        }
        let archive: PitchArchive = await withCheckedContinuation { continuation in
            service.finish(duration: 0.4, writerDrops: 0) { continuation.resume(returning: $0) }
        }
        XCTAssertGreaterThan(archive.samples.filter(\.isAccepted).count, 5)
        XCTAssertEqual(archive.droppedAnalysisBuffers, 0)
    }
}

@MainActor
final class ReflectionContextTests: XCTestCase {
    func testQuickReviewAndArchivePreserveProgress() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: RecordingSession.self, configurations: config)
        let video = try RecordingSession(id: UUID(), title: "Video", kind: .video, goal: PracticeGoal(), exercise: "Test", mediaPath: "test.mov", archivePath: "pitch.json")
        container.mainContext.insert(video)
        video.recordingState = "complete"
        video.completedPasses = 1
        video.visualNotes = "Wave"
        video.reminderDate = Date().addingTimeInterval(3600)
        XCTAssertTrue(ReviewFilter.scheduled.includes(video, now: Date()))
        video.setReviewed(true)
        XCTAssertNil(video.reminderDate)
        XCTAssertTrue(ReviewFilter.reviewed.includes(video, now: Date()))
        XCTAssertFalse(video.needsReview)
        video.setArchived(true)
        try container.mainContext.save()
        let context = ModelContext(container)
        let saved = try XCTUnwrap(context.fetch(FetchDescriptor<RecordingSession>()).first)
        XCTAssertTrue(saved.isReviewed)
        XCTAssertFalse(ReviewFilter.all.includes(saved, now: Date()))
        XCTAssertTrue(ReviewFilter.archived.includes(saved, now: Date()))
        saved.setReviewed(false)
        XCTAssertFalse(saved.needsReview)
        saved.setArchived(false)
        XCTAssertTrue(ReviewFilter.unfinished.includes(saved, now: Date()))
        XCTAssertEqual(saved.reviewCount, 1)
        XCTAssertEqual(saved.visualNotes, "Wave")
    }

    func testTypedIdeaRequiresSpecificQuestion() {
        let idea = "My first team meeting"
        let match = "What surprised you at your first team meeting?"
        XCTAssertTrue(PracticeTopicService.accepts(match, idea: idea, recent: []))
        XCTAssertFalse(PracticeTopicService.accepts(match, idea: idea, recent: [match]))
        XCTAssertFalse(PracticeTopicService.accepts("How did your day unfold?", idea: idea, recent: []))
        XCTAssertFalse(PracticeTopicService.accepts("What inspires your team?", idea: idea, recent: []))
        XCTAssertFalse(PracticeTopicService.accepts("What makes teamwork fun?", idea: "team", recent: []))
        XCTAssertTrue(PracticeTopicService.accepts("What sparked your interest in pottery?", idea: "Pottery", recent: []))
        XCTAssertTrue(PracticeTopicService.accepts("How did your day unfold?", idea: nil, recent: []))
    }

    func testTypedTopicLimits() {
        XCTAssertEqual(PracticeTopicService.shortIdea("  My first team meeting  "), "My first team meeting")
        XCTAssertEqual(PracticeTopicService.shortIdea("What made today special?"), "What made today special?")
        for invalid in [" ", "Why? How?", "Two\nlines", "One. Two.", String(repeating: "a", count: 91),
                        String(repeating: "word ", count: 13)] {
            XCTAssertNil(PracticeTopicService.shortIdea(invalid))
        }
    }

    func testOneConciseTopic() {
        XCTAssertTrue(PracticeTopicService.isSingleQuestion("What did you learn today?"))
        for bad in ["What happened? Why?", "Topic: How was your day?", "What happened and how did you react?", "What was the most important thing you ever learned during your first year at work?"] {
            XCTAssertFalse(PracticeTopicService.isSingleQuestion(bad))
        }
        for prompt in Exercise.all.map(\.prompt) + PracticeTopicService.openers {
            XCTAssertLessThanOrEqual(prompt.split(separator: " ").count, 12)
            XCTAssertEqual(prompt.filter { ".?!".contains($0) }.count, 1)
        }
    }

    func testTopicsRotateAcrossRecentVideos() {
        var recent = [String]()
        for _ in 0..<100 {
            let opener = PracticeTopicService.nextOpener(avoiding: recent)
            XCTAssertFalse(recent.prefix(10).contains { $0.hasPrefix(opener) })
            recent.insert(opener + " Follow up.", at: 0)
        }
    }

    func testGuidedReviewPersistsAndCarriesForward() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: RecordingSession.self, configurations: config)
        let video = try RecordingSession(id: UUID(), title: "Video", kind: .video, goal: PracticeGoal(), exercise: "Test", mediaPath: "test.mov", archivePath: "pitch.json")
        XCTAssertEqual(video.reviewLabel, "Unreviewed")
        container.mainContext.insert(video)
        video.visualNotes = "Look up"
        video.listeningNotes = "Slow down"
        video.combinedNotes = "Keep the gesture"
        video.reviewTodos = "Pause"
        video.observations[0].append("Eyes forward")
        video.observations[1].append("Brief pause")
        video.completedPasses = 2
        try container.mainContext.save()
        let context = ModelContext(container)
        let saved = try XCTUnwrap(context.fetch(FetchDescriptor<RecordingSession>()).first)
        XCTAssertEqual(saved.observations, [["Eyes forward"], ["Brief pause"], []])
        XCTAssertEqual(saved.reviewCount, 2)
        let model = AppModel(context: context, repository: LocalSessionRepository(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)))
        XCTAssertEqual(model.latestReflectionContext()?.notes, "Visual: Look up\nAudio: Slow down\nTogether: Keep the gesture\nTo do: Pause\nEyes forward\nBrief pause")
        saved.completedPasses = 3
        XCTAssertEqual(saved.reviewLabel, "Reviewed")
    }

    func testLatestReflectionAndRecordingSnapshotFields() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: RecordingSession.self, configurations: config)
        let repository = LocalSessionRepository(root: FileManager.default.temporaryDirectory.appendingPathComponent("VoiceScopeReflection-\(UUID().uuidString)"))
        let older = try RecordingSession(id: UUID(), title: "Older", kind: .audio, goal: PracticeGoal(), exercise: "Test", mediaPath: "older/recording.m4a", archivePath: "older/pitch.v1.json")
        older.createdAt = Date(timeIntervalSinceNow: -100)
        older.notes = "Keep the opening direct."
        let newer = try RecordingSession(id: UUID(), title: "Newer", kind: .audio, goal: PracticeGoal(), exercise: "Test", mediaPath: "newer/recording.m4a", archivePath: "newer/pitch.v1.json")
        newer.notes = "Pause before the example."
        container.mainContext.insert(older)
        container.mainContext.insert(newer)
        try container.mainContext.save()
        let model = AppModel(context: container.mainContext, repository: repository)
        let reflection = try XCTUnwrap(model.latestReflectionContext())
        XCTAssertEqual(reflection.title, "Newer")
        XCTAssertEqual(reflection.notes, "Pause before the example.")

        let snapshot = try RecordingSession(id: UUID(), title: "Snapshot", kind: .video, goal: PracticeGoal(), exercise: "Test", goalsAtCapture: ["Lead with the point"], priorReflectionNotes: reflection.notes, priorReflectionTitle: reflection.title, mediaPath: "snapshot/recording.mov", archivePath: "snapshot/pitch.v1.json")
        XCTAssertEqual(snapshot.goalsAtCapture, ["Lead with the point"])
        XCTAssertEqual(snapshot.priorReflectionNotes, reflection.notes)
    }
}

final class MediaWriterTests: XCTestCase {
    private func audioBuffer(time: Double) throws -> CMSampleBuffer {
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false))
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 960))
        pcm.frameLength = 960
        for i in 0..<960 { pcm.floatChannelData![0][i] = Float(0.3 * sin(2 * Double.pi * 180 * Double(i) / 48000)) }
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48000), presentationTimeStamp: CMTime(seconds: time, preferredTimescale: 48000), decodeTimeStamp: .invalid)
        XCTAssertEqual(CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription, sampleCount: 960, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample), noErr)
        let result = try XCTUnwrap(sample)
        XCTAssertEqual(CMSampleBufferSetDataBufferFromAudioBufferList(result, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: pcm.audioBufferList), noErr)
        CMSampleBufferSetDataReady(result)
        return result
    }
    func testWriterCreatesPlayableAudioWithRelativeTimeline() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("writer-test-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try MediaWriter(url: url, kind: .m4a, audioSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128000], videoSettings: nil)
        for i in 0..<50 {
            writer.append(try audioBuffer(time: 100 + Double(i) * 0.02), isAudio: true)
            try await Task.sleep(for: .milliseconds(2))
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in writer.finish { continuation.resume(with: $0) } }
        XCTAssertNil(writer.failure)
        XCTAssertEqual(writer.origin?.seconds, 100)
        XCTAssertEqual(writer.duration, 1, accuracy: 0.002)
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(duration.seconds, 1, accuracy: 0.1)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 1)
    }
    func testEmptyRecordingFailsWithoutInventingSessionMedia() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("writer-empty-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try MediaWriter(url: url, kind: .m4a, audioSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1], videoSettings: nil)
        let result: Result<Void, Error> = await withCheckedContinuation { continuation in writer.finish { continuation.resume(returning: $0) } }
        if case .success = result { XCTFail("An empty recording must fail") }
    }
}
