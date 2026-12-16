import Foundation

public enum WAVEncoder {
    public static let sampleRate: UInt32 = 16_000
    public static let channels: UInt16 = 1
    public static let bitsPerSample: UInt16 = 16
    public static let bytesPerSample: UInt32 = 2
    public static let chunkBytes100ms: Int = 3_200 // 16,000 Hz * 0.1s * 2 bytes

    /// Wraps raw 16kHz, 16-bit signed little-endian mono PCM data in a standard 44-byte RIFF/WAVE header.
    public static func encodePCM16ToWAV(
        pcmData: Data,
        sampleRate: UInt32 = sampleRate,
        channels: UInt16 = channels,
        bitsPerSample: UInt16 = bitsPerSample
    ) -> Data {
        let dataSize = UInt32(pcmData.count)
        let chunkSize = 36 + dataSize
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)

        var wav = Data(capacity: 44 + pcmData.count)
        wav.append(contentsOf: "RIFF".utf8)
        wav.appendLittleEndian(chunkSize)
        wav.append(contentsOf: "WAVE".utf8)

        // fmt subchunk
        wav.append(contentsOf: "fmt ".utf8)
        wav.appendLittleEndian(UInt32(16))         // Subchunk1Size (PCM)
        wav.appendLittleEndian(UInt16(1))          // AudioFormat (1 = PCM)
        wav.appendLittleEndian(channels)           // NumChannels
        wav.appendLittleEndian(sampleRate)         // SampleRate
        wav.appendLittleEndian(byteRate)           // ByteRate
        wav.appendLittleEndian(blockAlign)         // BlockAlign
        wav.appendLittleEndian(bitsPerSample)      // BitsPerSample

        // data subchunk
        wav.append(contentsOf: "data".utf8)
        wav.appendLittleEndian(dataSize)
        wav.append(pcmData)
        return wav
    }

    /// Converts normalized Float32 [-1.0, 1.0] samples to 16-bit signed little-endian PCM data.
    public static func float32ToPCM16Data(_ samples: [Float]) -> Data {
        var data = Data(capacity: samples.count * 2)
        for sample in samples {
            let clamped = max(-1.0, min(1.0, sample))
            let scaled = clamped < 0 ? clamped * 32768.0 : clamped * 32767.0
            let int16Sample = Int16(scaled.rounded()).littleEndian
            withUnsafeBytes(of: int16Sample) { data.append(contentsOf: $0) }
        }
        return data
    }

    /// Computes root-mean-square amplitude for Int16 PCM samples normalized to [0.0, 1.0].
    public static func computeRMS(pcm16Data: Data) -> Float {
        let sampleCount = pcm16Data.count / 2
        guard sampleCount > 0 else { return 0 }

        var sumSquares: Double = 0
        pcm16Data.withUnsafeBytes { rawBuffer in
            let samples = rawBuffer.bindMemory(to: Int16.self)
            for i in 0..<sampleCount {
                let normalized = Double(Int16(littleEndian: samples[i])) / 32768.0
                sumSquares += normalized * normalized
            }
        }
        return Float(sqrt(sumSquares / Double(sampleCount)))
    }

    /// Duration in seconds for 16kHz 16-bit mono PCM byte length.
    public static func durationSeconds(pcm16ByteCount: Int, sampleRate: UInt32 = sampleRate) -> Double {
        let bytesPerSecond = Double(sampleRate) * Double(bytesPerSample)
        guard bytesPerSecond > 0 else { return 0 }
        return Double(pcm16ByteCount) / bytesPerSecond
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
