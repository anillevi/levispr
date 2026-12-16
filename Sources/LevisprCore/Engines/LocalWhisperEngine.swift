import Foundation

public struct LocalWhisperEngine: Sendable {
    public init() {}

    public static func modelsDirectory() throws -> URL {
        let appSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = appSupport
            .appendingPathComponent("Levispr", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func modelFileURL(for variant: WhisperModelVariant) throws -> URL {
        try modelsDirectory().appendingPathComponent(variant.rawValue)
    }

    public static func isModelDownloaded(_ variant: WhisperModelVariant) -> Bool {
        guard let url = try? modelFileURL(for: variant) else { return false }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else {
            return false
        }
        return size.int64Value > 1_000_000
    }

    public static func modelSizeOnDisk(_ variant: WhisperModelVariant) -> Int64? {
        guard let url = try? modelFileURL(for: variant),
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else {
            return nil
        }
        return size.int64Value
    }

    public static func deleteModel(_ variant: WhisperModelVariant) throws {
        let url = try modelFileURL(for: variant)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    public static func resolveWhisperBinary(customPath: String = "") -> URL? {
        var candidates: [String] = []
        let trimmed = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            candidates.append(trimmed)
        }
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("whisper-cli").path)
        }
        candidates.append(contentsOf: [
            "/opt/homebrew/bin/whisper-cli",
            "/opt/homebrew/bin/whisper-cpp",
            "/usr/local/bin/whisper-cli",
            "/usr/local/bin/whisper-cpp"
        ])

        for path in candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    public static func isReady(variant: WhisperModelVariant, customBinaryPath: String = "") -> Bool {
        resolveWhisperBinary(customPath: customBinaryPath) != nil && isModelDownloaded(variant)
    }

    public func downloadModel(
        _ variant: WhisperModelVariant,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let destination = try Self.modelFileURL(for: variant)
        let tempURL = destination.appendingPathExtension("download")
        if FileManager.default.fileExists(atPath: tempURL.path) {
            try? FileManager.default.removeItem(at: tempURL)
        }

        let (bytes, response) = try await URLSession.shared.bytes(from: variant.downloadURL)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw TranscriptionError.localEngineUnavailable("Model download failed (HTTP error).")
        }

        let expectedLength = http.expectedContentLength
        FileManager.default.createFile(atPath: tempURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: tempURL)

        var received: Int64 = 0
        var buffer = Data()
        buffer.reserveCapacity(128 * 1024)
        var lastReportedProgress: Double = -1

        do {
            for try await byte in bytes {
                buffer.append(byte)
                received += 1
                if buffer.count >= 64 * 1024 {
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                    if expectedLength > 0 {
                        let progress = Double(received) / Double(expectedLength)
                        if progress - lastReportedProgress >= 0.01 {
                            lastReportedProgress = progress
                            onProgress(min(progress, 0.99))
                        }
                    }
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
            }
            try handle.close()

            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: tempURL, to: destination)
            onProgress(1.0)
            return destination
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }
    }

    public func transcribe(
        wavData: Data,
        variant: WhisperModelVariant,
        customBinaryPath: String = "",
        languageCode: String = "",
        customVocabulary: [String] = []
    ) async throws -> TranscriptionResult {
        guard !wavData.isEmpty else {
            throw TranscriptionError.emptyAudio
        }
        guard let binaryURL = Self.resolveWhisperBinary(customPath: customBinaryPath) else {
            throw TranscriptionError.localEngineUnavailable(
                "whisper-cli not found. Install via `brew install whisper-cpp` or set its path in Engines & Privacy."
            )
        }
        let modelURL = try Self.modelFileURL(for: variant)
        guard Self.isModelDownloaded(variant) else {
            throw TranscriptionError.localEngineUnavailable(
                "Model \(variant.rawValue) is not downloaded. Download it in Engines & Privacy."
            )
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("levispr-whisper-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let wavURL = tempDir.appendingPathComponent("input.wav")
        let outputPrefix = tempDir.appendingPathComponent("transcript")
        try wavData.write(to: wavURL)

        var arguments = [
            "-m", modelURL.path,
            "-f", wavURL.path,
            "--no-timestamps",
            "--output-txt",
            "-of", outputPrefix.path
        ]

        let trimmedLang = languageCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedLang.isEmpty {
            let shortLang = trimmedLang.split(separator: "-").first.map(String.init) ?? trimmedLang
            arguments.append(contentsOf: ["-l", shortLang])
        } else {
            arguments.append(contentsOf: ["-l", "auto"])
        }

        let promptHint = customVocabulary.prefix(40).joined(separator: ", ")
        if !promptHint.isEmpty {
            arguments.append(contentsOf: ["--prompt", promptHint])
        }

        return try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = binaryURL
            process.arguments = arguments

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            process.terminationHandler = { proc in
                let txtURL = outputPrefix.appendingPathExtension("txt")
                if proc.terminationStatus == 0,
                   let fileText = try? String(contentsOf: txtURL, encoding: .utf8) {
                    let cleaned = fileText
                        .replacingOccurrences(of: "\r\n", with: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(returning: TranscriptionResult(
                        text: cleaned,
                        engineUsed: "whisper.cpp (\(variant.rawValue))"
                    ))
                    return
                }

                let stdoutText = String(
                    data: stdoutPipe.fileHandleForReading.readDataToEndOfFile(),
                    encoding: .utf8
                )?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if proc.terminationStatus == 0 && !stdoutText.isEmpty {
                    continuation.resume(returning: TranscriptionResult(
                        text: stdoutText,
                        engineUsed: "whisper.cpp (\(variant.rawValue))"
                    ))
                    return
                }

                let stderrText = String(
                    data: stderrPipe.fileHandleForReading.readDataToEndOfFile(),
                    encoding: .utf8
                )?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "whisper-cli exited with status \(proc.terminationStatus)"
                continuation.resume(throwing: TranscriptionError.localEngineUnavailable(stderrText))
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: TranscriptionError.localEngineUnavailable(error.localizedDescription))
            }
        }
    }
}
