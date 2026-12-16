import AVFoundation
import Foundation
import Observation

struct TalkbackSession: Decodable {
    let url: URL
    let codec: String
    let samplingRate: Int

    func encoderArguments(inputRate: Int, allowLoopback: Bool = false) throws -> [String] {
        guard let host = url.host, let port = url.port, (1...65535).contains(port),
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil, url.path.isEmpty,
              Self.isLAN(host, allowLoopback: allowLoopback), (8_000...48_000).contains(samplingRate) else {
            throw TalkbackError.endpoint
        }

        let destination: String
        let encoding: [String]
        switch (codec.lowercased(), url.scheme) {
        case ("opus", "rtp"), ("opus", "udp"):
            guard [8_000, 12_000, 16_000, 24_000, 48_000].contains(samplingRate) else { throw TalkbackError.format }
            encoding = ["-c:a", "libopus", "-application", "voip", "-frame_duration", "20", "-f", "rtp"]
            destination = "rtp://\(host):\(port)"
        case ("aac", "rtp"), ("aac", "udp"):
            encoding = ["-c:a", "aac", "-profile:a", "aac_low", "-f", "adts"]
            destination = "udp://\(host):\(port)"
        default:
            throw TalkbackError.format
        }

        return ["-hide_banner", "-loglevel", "quiet", "-nostdin", "-probesize", "32", "-analyzeduration", "0",
                "-f", "f32le", "-ac", "1", "-ar", String(inputRate), "-i", "pipe:0",
                "-ac", "1", "-ar", String(samplingRate)] + encoding + ["-flush_packets", "1", destination]
    }

    private static func isLAN(_ host: String, allowLoopback: Bool) -> Bool {
        let bytes = host.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard bytes.count == 4, bytes.map(String.init).joined(separator: ".") == host else { return false }
        return bytes[0] == 10 || (bytes[0] == 172 && (16...31).contains(bytes[1]))
            || (bytes[0] == 192 && bytes[1] == 168) || (allowLoopback && host == "127.0.0.1")
    }
}

enum TalkbackError: LocalizedError {
    case microphone, permission, endpoint, format, encoder
    var errorDescription: String? {
        switch self {
        case .microphone: "Connect or select a microphone in macOS Sound settings."
        case .permission: "Allow Camera Desk to use the microphone in macOS Privacy & Security."
        case .endpoint: "Protect did not return a local talkback destination."
        case .format: "This camera requested an audio format Camera Desk does not support."
        case .encoder: "The talkback encoder stopped. Check that Homebrew FFmpeg is installed."
        }
    }
}

@MainActor @Observable
final class Talkback {
    private(set) var cameraID: String?
    private(set) var sending = false
    var error: String?
    private var task: Task<Void, Never>?
    private var capture: AVAudioEngine?
    private var run = UUID()

    func start(_ camera: Camera, api: ProtectAPI) {
        guard camera.online, camera.featureFlags?.hasSpeaker == true, cameraID == nil else { return }
        error = nil
        cameraID = camera.id
        let id = UUID()
        run = id
        task = Task {
            do {
                // Request permission first. Releasing the button during the prompt cancels this session.
                guard AVCaptureDevice.default(for: .audio) != nil else { throw TalkbackError.microphone }
                guard await AVCaptureDevice.requestAccess(for: .audio) else { throw TalkbackError.permission }
                try Task.checkCancellation()
                let session = try await api.talkback(for: camera)
                try Task.checkCancellation()
                try await transmit(session)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            if run == id { stop() }
        }
    }

    func stop() {
        run = UUID()
        cameraID = nil
        sending = false
        task?.cancel()
        task = nil
        if let capture {
            capture.inputNode.removeTap(onBus: 0)
            capture.stop()
            self.capture = nil
        }
    }

    private func transmit(_ session: TalkbackSession) async throws {
        guard let executable = StreamProcess.ffmpeg else { throw TalkbackError.encoder }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0, format.commonFormat == .pcmFormatFloat32,
              !format.isInterleaved || format.channelCount == 1 else {
            throw TalkbackError.microphone
        }
        let rate = Int(format.sampleRate.rounded())
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = try session.encoderArguments(inputRate: rate)
        process.environment = [:]
        process.standardInput = pipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let (chunks, writer) = AsyncStream.makeStream(of: Data.self, bufferingPolicy: .bufferingNewest(3))
        process.terminationHandler = { _ in writer.finish() }
        try process.run()
        // If FFmpeg closes the pipe first, report EPIPE through FileHandle instead of exiting the app.
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let closeStream: @Sendable () -> Void = {
            writer.finish()
            // Dropping queued microphone audio also prevents a trailing packet after release.
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        defer { closeStream() }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let count = Int(buffer.frameLength) * MemoryLayout<Float>.size
            writer.yield(Data(bytes: samples, count: count))
        }
        capture = engine
        try engine.start()
        sending = true

        try await withTaskCancellationHandler {
            let finish = Task.detached {
                defer { try? pipe.fileHandleForWriting.close() }
                for await chunk in chunks {
                    try pipe.fileHandleForWriting.write(contentsOf: chunk)
                }
            }
            let watchdog = Task {
                try await Task.sleep(for: .seconds(30))
                stop()
            }
            defer { watchdog.cancel() }
            do {
                try await finish.value
            } catch {
                if !Task.isCancelled { throw TalkbackError.encoder }
            }
            if !Task.isCancelled { throw TalkbackError.encoder }
        } onCancel: { closeStream() }
    }
}
