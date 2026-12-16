import AppKit
import SwiftUI

@main
enum Launch {
    @MainActor static func main() {
        if CommandLine.arguments.count == 4 && CommandLine.arguments[1] == "--capture-showcase" {
            do {
                _ = NSApplication.shared
                try Showcase.capture(from: URL(fileURLWithPath: CommandLine.arguments[2]),
                                     to: URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true))
            } catch {
                FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
                exit(1)
            }
            return
        }
        if CommandLine.arguments.contains("--configure") {
            do {
                guard let data = try FileHandle.standardInput.readToEnd() else { throw DeskError.setup }
                try Connection.save(data)
                print("Protect connection saved in macOS Keychain.")
            } catch {
                FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
                exit(1)
            }
            return
        }
        if CommandLine.arguments.contains("--verify") {
            Task { await Diagnostics.run() }
            dispatchMain()
        }
        CameraDeskApp.main()
    }
}

struct CameraDeskApp: App {
    @NSApplicationDelegateAdaptor(CameraDeskDelegate.self) private var appDelegate
    @State private var desk = Desk()

    var body: some Scene {
        Window("Camera Desk", id: "camera-desk") {
            LibraryView(desk: desk)
                .frame(minWidth: 700, minHeight: 480)
        }
        .defaultSize(width: 1160, height: 790)
    }
}

enum Diagnostics {
    static func run() async {
        do {
            let api = try ProtectAPI(Connection.load())
            print("Protect \(try await api.version())")
            let cameras = try await api.cameras()
            print("Cameras: \(cameras.count), connected: \(cameras.filter(\.online).count)")
            print("Saved Protect views: \(try await api.liveViews().count)")
            let socket = api.events()
            defer { socket.cancel(with: .normalClosure, reason: nil) }
            try await socket.awaitPong()
            print("Live activity: WebSocket ping acknowledged")
            var video = 0
            var audio = 0
            for camera in cameras where camera.online {
                let urls = try await api.streams(for: camera.id)
                guard let low = Quality.auto.stream(in: urls, focused: false) else { continue }
                let size = CGSize(width: 640, height: 360)
                let player = try StreamProcess(api: api, stream: low, audio: false, size: size)
                if try player.videoFrame(size: size) != nil { video += 1 }
                player.stop()
                if camera.audio {
                    let player = try StreamProcess(api: api, stream: low, audio: true)
                    if try player.read(960 * 4) != nil { audio += 1 }
                    player.stop()
                }
                if video == 1 { print("Snapshot JPEG bytes: \(try await api.snapshot(for: camera).count)") }
            }
            print("Video decoded: \(video)/\(cameras.filter(\.online).count)")
            print("Audio decoded: \(audio)/\(cameras.filter { $0.online && $0.audio }.count)")
            exit(video == cameras.filter(\.online).count && audio == cameras.filter { $0.online && $0.audio }.count ? 0 : 2)
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
