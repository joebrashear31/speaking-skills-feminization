import AVFoundation

enum PCMConverter {
    /// AVAudioConverter handles channel layout, interleaving, integer/float PCM, and rate changes.
    static func mono(_ sample: CMSampleBuffer) throws -> (samples: [Float], rate: Double) {
        guard let format = sample.formatDescription.flatMap({ AVAudioFormat(cmAudioFormatDescription: $0) }) else { throw ConversionError.invalidFormat }
        let count = AVAudioFrameCount(CMSampleBufferGetNumSamples(sample))
        guard count > 0, let source = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { throw ConversionError.invalidFormat }
        source.frameLength = count
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(count), into: source.mutableAudioBufferList)
        guard status == noErr, let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate, channels: format.channelCount, interleaved: false),
              let converter = AVAudioConverter(from: format, to: outputFormat),
              let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: count) else { throw ConversionError.invalidFormat }
        var supplied = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, state in
            if supplied { state.pointee = .noDataNow; return nil }
            supplied = true; state.pointee = .haveData; return source
        }
        if let error { throw error }
        guard let channels = output.floatChannelData else { throw ConversionError.invalidFormat }
        var mono = [Float](repeating: 0, count: Int(output.frameLength))
        for channel in 0..<Int(outputFormat.channelCount) {
            for frame in mono.indices { mono[frame] += channels[channel][frame] / Float(outputFormat.channelCount) }
        }
        return (mono, outputFormat.sampleRate)
    }
    enum ConversionError: LocalizedError {
        case invalidFormat
        var errorDescription: String? { "The microphone audio format could not be converted. Try the built-in microphone." }
    }
}
