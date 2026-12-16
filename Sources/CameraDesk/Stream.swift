import AVFoundation
import CoreGraphics
import Foundation

final class StreamProcess: @unchecked Sendable {
    private let process = Process()
    private let output = Pipe()
    private let input = Pipe()

    static let ffmpeg: URL? = {
        for path in ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        where FileManager.default.isExecutableFile(atPath: path) {
            let tool = Process()
            let output = Pipe()
            tool.executableURL = URL(fileURLWithPath: path)
            tool.arguments = ["-hide_banner", "-h", "demuxer=rtsp"]
            tool.standardOutput = output
            tool.standardError = FileHandle.nullDevice
            do {
                try tool.run()
                let help = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                tool.waitUntilExit()
                if tool.terminationStatus == 0 && ["-ca_file", "-tls_verify", "-verifyhost"].allSatisfy(help.contains) {
                    return tool.executableURL
                }
            } catch { continue }
        }
        return nil
    }()

    init(api: ProtectAPI, stream: URL, audio: Bool, size: CGSize = .zero, fps: Int = 12) throws {
        guard let ffmpeg = Self.ffmpeg else { throw DeskError.media }
        var args = ["-hide_banner", "-loglevel", "quiet", "-nostdin",
                    "-f", "concat", "-safe", "0", "-protocol_whitelist", "pipe,tcp,tls,rtp,rtsp,rtsps,crypto",
                    "-i", "pipe:0"]
        if audio {
            args += ["-map", "0:a:0", "-vn", "-ac", "1", "-ar", "24000", "-f", "f32le", "-flush_packets", "1"]
        } else {
            let width = Int(size.width)
            let height = Int(size.height)
            let filter = "fps=\(fps),scale=\(width):\(height):force_original_aspect_ratio=decrease,pad=\(width):\(height):(ow-iw)/2:(oh-ih)/2,setsar=1"
            args += ["-map", "0:v:0", "-an", "-vf", filter, "-pix_fmt", "bgra", "-threads", "1", "-f", "rawvideo"]
        }
        process.executableURL = ffmpeg
        process.arguments = args + ["pipe:1"]
        process.environment = [:]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        // Feed the private RTSPS URL through stdin. The process argument list contains no token.
        let caPath = api.caURL.path.replacingOccurrences(of: "'", with: "'\\''")
        let manifest = """
            ffconcat version 1.0
            file '\(stream.absoluteString)'
            option rtsp_transport tcp
            option allowed_media_types \(audio ? "audio" : "video")
            option timeout 8000000
            option ca_file '\(caPath)'
            option verifyhost \(api.profile.certificateName)
            option tls_verify 1

            """
        do {
            try input.fileHandleForWriting.write(contentsOf: Data(manifest.utf8))
            try input.fileHandleForWriting.close()
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        // A decoder can be blocked writing to a full pipe when the view stops reading it.
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }

    deinit { stop() }

    func read(_ length: Int) throws -> Data? {
        var buffer = Data()
        buffer.reserveCapacity(length)
        while buffer.count < length {
            guard let chunk = try output.fileHandleForReading.read(upToCount: length - buffer.count),
                  !chunk.isEmpty else { return nil }
            buffer.append(chunk)
        }
        return buffer
    }

    func videoFrame(size: CGSize) throws -> CGImage? {
        let width = Int(size.width)
        let height = Int(size.height)
        let stride = width * 4
        guard let data = try read(stride * height), let provider = CGDataProvider(data: data as CFData) else { return nil }
        let bitmap = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue))
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: stride, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmap,
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

@MainActor
final class Speaker {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!
    private var playback = UUID()

    init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
    }

    func stop() {
        playback = UUID()
        player.stop()
        engine.stop()
    }

    func volume(_ value: Double) { player.volume = Float(value) }

    func play(_ decoder: StreamProcess, volume: Double, ready: () -> Void) async throws {
        stop()
        let run = playback
        defer { if playback == run { stop() } }
        try engine.start()
        player.volume = Float(volume)
        let frames: AVAudioFrameCount = 960
        var primed = false
        try await withTaskCancellationHandler {
            while !Task.isCancelled && run == playback {
                let read = Task.detached { try decoder.read(Int(frames) * MemoryLayout<Float>.size) }
                guard let pcm = try await read.value else { throw DeskError.noAudio }
                guard !Task.isCancelled && run == playback else { break }
                guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
                      let samples = buffer.floatChannelData?.pointee else { throw DeskError.noAudio }
                buffer.frameLength = frames
                pcm.copyBytes(to: UnsafeMutableRawBufferPointer(start: samples, count: pcm.count))
                if !primed {
                    player.scheduleBuffer(buffer, completionCallbackType: .dataConsumed) { _ in }
                    player.play()
                    primed = true
                    ready()
                } else {
                    await withCheckedContinuation { continuation in
                        player.scheduleBuffer(buffer, completionCallbackType: .dataConsumed) { _ in continuation.resume() }
                    }
                }
            }
        } onCancel: { decoder.stop() }
    }
}
