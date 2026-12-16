@preconcurrency import AVFoundation
import CoreAudio
import Foundation

public struct AudioInputDevice: Identifiable, Sendable, Equatable, Hashable {
    public let id: String      // CoreAudio UID
    public let name: String
    public let deviceID: AudioDeviceID

    public init(id: String, name: String, deviceID: AudioDeviceID) {
        self.id = id
        self.name = name
        self.deviceID = deviceID
    }
}

public struct RecordedAudio: Sendable {
    public let pcm16Data: Data
    public let wavData: Data
    public let durationSeconds: Double

    public init(pcm16Data: Data, wavData: Data, durationSeconds: Double) {
        self.pcm16Data = pcm16Data
        self.wavData = wavData
        self.durationSeconds = durationSeconds
    }
}

public enum AudioCaptureError: Error, LocalizedError, Sendable {
    case invalidInputFormat
    case converterCreationFailed
    case audioEngineFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidInputFormat:
            return "No valid microphone input format was detected."
        case .converterCreationFailed:
            return "Failed to configure 16 kHz mono audio converter."
        case .audioEngineFailed(let detail):
            return "Audio capture failed: \(detail)"
        }
    }
}

private final class PCMBufferBox: @unchecked Sendable {
    private let lock = NSLock()
    private var accumulatedPCM = Data()
    private var pendingStreamChunk = Data()

    func reset() {
        lock.lock()
        accumulatedPCM.removeAll(keepingCapacity: true)
        pendingStreamChunk.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    func append(_ data: Data, chunkSize: Int) -> [Data] {
        lock.lock()
        defer { lock.unlock() }
        accumulatedPCM.append(data)
        pendingStreamChunk.append(data)

        var readyChunks: [Data] = []
        while pendingStreamChunk.count >= chunkSize {
            let chunk = pendingStreamChunk.prefix(chunkSize)
            readyChunks.append(Data(chunk))
            pendingStreamChunk.removeFirst(chunkSize)
        }
        return readyChunks
    }

    func drainAll() -> (pcm: Data, trailingChunk: Data?) {
        lock.lock()
        defer { lock.unlock() }
        let pcm = accumulatedPCM
        let trailing = pendingStreamChunk.isEmpty ? nil : pendingStreamChunk
        accumulatedPCM = Data()
        pendingStreamChunk = Data()
        return (pcm, trailing)
    }
}

public final class AudioCaptureEngine: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let bufferBox = PCMBufferBox()
    private let stateLock = NSLock()
    private var isCapturing = false

    public var onRMSLevel: (@Sendable (Float) -> Void)?
    public var onPCMChunk: (@Sendable (Data) -> Void)?

    public init() {}

    public func startRecording(preferredDeviceUID: String? = nil) throws {
        stateLock.lock()
        defer { stateLock.unlock() }

        if isCapturing {
            _ = stopInternal(discard: true)
        }

        bufferBox.reset()

        let inputNode = engine.inputNode
        if let uid = preferredDeviceUID, !uid.isEmpty,
           let device = Self.availableInputDevices().first(where: { $0.id == uid }),
           let audioUnit = inputNode.audioUnit {
            var deviceID = device.deviceID
            AudioUnitSetProperty(
                audioUnit,
                kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global,
                0,
                &deviceID,
                UInt32(MemoryLayout<AudioDeviceID>.size)
            )
        }

        let hardwareFormat = inputNode.outputFormat(forBus: 0)
        guard hardwareFormat.sampleRate > 0, hardwareFormat.channelCount > 0 else {
            throw AudioCaptureError.invalidInputFormat
        }

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: Double(WAVEncoder.sampleRate),
            channels: AVAudioChannelCount(WAVEncoder.channels),
            interleaved: true
        ) else {
            throw AudioCaptureError.converterCreationFailed
        }

        guard let converter = AVAudioConverter(from: hardwareFormat, to: targetFormat) else {
            throw AudioCaptureError.converterCreationFailed
        }

        let box = bufferBox
        let rmsCallback = onRMSLevel
        let chunkCallback = onPCMChunk

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: hardwareFormat) { buffer, _ in
            let ratio = targetFormat.sampleRate / hardwareFormat.sampleRate
            let outCapacity = max(AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64, 256)
            guard let convertedBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else {
                return
            }

            nonisolated(unsafe) var consumed = false
            nonisolated(unsafe) let inputBuffer = buffer
            var conversionError: NSError?
            let status = converter.convert(to: convertedBuffer, error: &conversionError) { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return inputBuffer
            }

            guard status != .error, conversionError == nil, convertedBuffer.frameLength > 0,
                  let int16ChannelData = convertedBuffer.int16ChannelData else {
                return
            }

            let byteCount = Int(convertedBuffer.frameLength) * Int(WAVEncoder.bytesPerSample)
            let pcmChunk = Data(bytes: int16ChannelData[0], count: byteCount)

            let rms = WAVEncoder.computeRMS(pcm16Data: pcmChunk)
            rmsCallback?(rms)

            let readyChunks = box.append(pcmChunk, chunkSize: WAVEncoder.chunkBytes100ms)
            if let chunkCallback {
                for chunk in readyChunks {
                    chunkCallback(chunk)
                }
            }
        }

        engine.prepare()
        do {
            try engine.start()
            isCapturing = true
        } catch {
            inputNode.removeTap(onBus: 0)
            throw AudioCaptureError.audioEngineFailed(error.localizedDescription)
        }
    }

    public func stopRecording() -> RecordedAudio {
        stateLock.lock()
        defer { stateLock.unlock() }
        return stopInternal(discard: false)
    }

    public func cancelRecording() {
        stateLock.lock()
        defer { stateLock.unlock() }
        _ = stopInternal(discard: true)
    }

    private func stopInternal(discard: Bool) -> RecordedAudio {
        if isCapturing {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            isCapturing = false
        }

        let (pcmData, trailingChunk) = bufferBox.drainAll()
        if discard {
            return RecordedAudio(pcm16Data: Data(), wavData: Data(), durationSeconds: 0)
        }

        if let trailingChunk, !trailingChunk.isEmpty {
            onPCMChunk?(trailingChunk)
        }

        let wavData = WAVEncoder.encodePCM16ToWAV(pcmData: pcmData)
        let duration = WAVEncoder.durationSeconds(pcm16ByteCount: pcmData.count)
        return RecordedAudio(pcm16Data: pcmData, wavData: wavData, durationSeconds: duration)
    }

    public static func availableInputDevices() -> [AudioInputDevice] {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize
        ) == noErr else {
            return []
        }

        let deviceCount = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = Array(repeating: AudioDeviceID(0), count: deviceCount)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize,
            &deviceIDs
        ) == noErr else {
            return []
        }

        var inputs: [AudioInputDevice] = []
        for deviceID in deviceIDs {
            guard hasInputStreams(deviceID: deviceID),
                  let uid = stringProperty(deviceID: deviceID, selector: kAudioDevicePropertyDeviceUID),
                  let name = stringProperty(deviceID: deviceID, selector: kAudioDevicePropertyDeviceNameCFString) else {
                continue
            }
            inputs.append(AudioInputDevice(id: uid, name: name, deviceID: deviceID))
        }
        return inputs
    }

    private static func hasInputStreams(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size)
        return status == noErr && size > 0
    }

    private static func stringProperty(deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var unmanagedString: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &unmanagedString) { ptr in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, ptr)
        }
        guard status == noErr, let cfString = unmanagedString?.takeRetainedValue() else {
            return nil
        }
        return cfString as String
    }
}
