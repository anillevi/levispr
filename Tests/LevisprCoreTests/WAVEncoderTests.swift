import Foundation
import Testing
@testable import LevisprCore

@Suite("WAVEncoder Tests")
struct WAVEncoderTests {
    @Test("Produces valid 44-byte 16kHz 16-bit mono RIFF/WAVE header")
    func wavHeaderEncoding() {
        let pcm = Data(repeating: 0x01, count: 3200) // 100ms at 16kHz 16-bit mono
        let wav = WAVEncoder.encodePCM16ToWAV(pcmData: pcm)

        #expect(wav.count == 44 + 3200)
        #expect(String(data: wav[0..<4], encoding: .ascii) == "RIFF")
        #expect(readUInt32LE(wav, at: 4) == UInt32(36 + 3200))
        #expect(String(data: wav[8..<12], encoding: .ascii) == "WAVE")
        #expect(String(data: wav[12..<16], encoding: .ascii) == "fmt ")
        #expect(readUInt32LE(wav, at: 16) == 16)
        #expect(readUInt16LE(wav, at: 20) == 1)      // PCM
        #expect(readUInt16LE(wav, at: 22) == 1)      // Mono
        #expect(readUInt32LE(wav, at: 24) == 16_000) // Sample rate
        #expect(readUInt32LE(wav, at: 28) == 32_000) // Byte rate
        #expect(readUInt16LE(wav, at: 32) == 2)      // Block align
        #expect(readUInt16LE(wav, at: 34) == 16)     // Bits per sample
        #expect(String(data: wav[36..<40], encoding: .ascii) == "data")
        #expect(readUInt32LE(wav, at: 40) == 3200)
        #expect(wav[44...] == pcm)
    }

    @Test("Float32 to PCM16 conversion clamps and computes RMS accurately")
    func float32ConversionAndRMS() {
        let samples: [Float] = [0.0, 0.5, -0.5, 1.5, -1.5]
        let pcm = WAVEncoder.float32ToPCM16Data(samples)
        #expect(pcm.count == 10)

        let decoded: [Int16] = pcm.withUnsafeBytes { raw in
            Array(raw.bindMemory(to: Int16.self)).map { Int16(littleEndian: $0) }
        }
        #expect(decoded[0] == 0)
        #expect(decoded[3] == 32767)
        #expect(decoded[4] == -32768)

        let rms = WAVEncoder.computeRMS(pcm16Data: pcm)
        #expect(rms > 0.65 && rms < 0.75)
        #expect(WAVEncoder.durationSeconds(pcm16ByteCount: 32_000) == 1.0)
    }

    private func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }
}
