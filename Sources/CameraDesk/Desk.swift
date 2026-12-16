import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class Desk {
    var showcaseFrames: [String: CGImage] = [:]
    var showcaseIcon: NSImage?
    var api: ProtectAPI?
    var cameras: [Camera] = []
    var urls: [String: [String: URL]] = [:]
    var streamErrors: [String: String] = [:]
    var liveViews: [ProtectView] = []
    var viewID: String?
    var version = ""
    var loading = false
    var error: String?
    var snapshotError: String?
    var saving = false
    var reloadID = UUID()
    var focus: String?
    var listening: String?
    var volume = 0.6
    var quality: Quality = .auto
    var columns = 2
    var events: [ProtectEvent] = []
    var eventState = "Connecting"
    var audioState = ""
    var audioError: String?
    var paused = false {
        didSet {
            if paused {
                listening = nil
                talkback.stop()
            }
        }
    }
    @ObservationIgnored lazy var speaker = Speaker()
    let talkback = Talkback()
    private let notifications = CameraNotifications()

    var listedCameras: [Camera] {
        guard let viewID, let saved = liveViews.first(where: { $0.id == viewID }) else { return cameras }
        var seen = Set<String>()
        return saved.slots.flatMap(\.cameras).filter { seen.insert($0).inserted }.compactMap(camera)
    }

    func camera(_ id: String) -> Camera? { cameras.first { $0.id == id } }

    func refresh() async {
        guard !loading, showcaseFrames.isEmpty else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let api = try api ?? ProtectAPI(Connection.load())
            self.api = api
            let devices = try await api.cameras()
            cameras = devices.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if let focus, camera(focus) == nil { show(nil) }
            if let listening, camera(listening)?.online != true { self.listening = nil }

            if let available = try? await api.liveViews() {
                liveViews = available
                if let viewID, !liveViews.contains(where: { $0.id == viewID }) { self.viewID = nil }
            }
            if let version = try? await api.version() { self.version = version }
            var current: [String: [String: URL]] = [:]
            var failures: [String: String] = [:]
            for camera in cameras where camera.online {
                do {
                    current[camera.id] = try await api.streams(for: camera.id)
                } catch {
                    current[camera.id] = urls[camera.id]
                    failures[camera.id] = error.localizedDescription
                }
            }
            urls = current
            streamErrors = failures
            reloadID = UUID()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func show(_ id: String?) {
        if id != focus { talkback.stop() }
        focus = id
        if let id, listening != id { listening = nil }
        if id == nil && quality == .package { quality = .auto }
    }

    func selectView(_ id: String?) {
        viewID = id
        show(nil)
        if let listening, !listedCameras.contains(where: { $0.id == listening }) { self.listening = nil }
    }

    func toggleAudio(_ id: String) {
        audioError = nil
        audioState = ""
        listening = listening == id ? nil : id
    }

    var audioURL: URL? {
        guard !paused, talkback.cameraID == nil, let listening, let streams = urls[listening] else { return nil }
        let focused = focus == listening
        return quality.stream(in: streams, focused: focused)
    }

    func playAudio() async {
        guard let api, let stream = audioURL, listening != nil else {
            if !Task.isCancelled { audioState = "" }
            return
        }
        audioState = "Connecting audio"
        do {
            let decoder = try StreamProcess(api: api, stream: stream, audio: true)
            try await speaker.play(decoder, volume: volume) { audioState = "Listening" }
        } catch {
            if !Task.isCancelled {
                audioError = error.localizedDescription
                listening = nil
            }
        }
    }

    func watchEvents() async {
        guard let api else { return }
        struct Envelope: Decodable { let type: String; let item: ProtectEvent }
        var wait = 2
        while !Task.isCancelled {
            eventState = "Connecting"
            let socket = api.events()
            defer { socket.cancel(with: .goingAway, reason: nil) }
            do {
                try await withTaskCancellationHandler {
                    try await socket.awaitPong()
                    eventState = "Connected"
                    wait = 2
                    while !Task.isCancelled {
                        let message = try await socket.receive()
                        let data: Data
                        switch message {
                        case .string(let text): data = Data(text.utf8)
                        case .data(let payload): data = payload
                        @unknown default: continue
                        }
                        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else { continue }
                        let event = envelope.item
                        if let source = event.device.flatMap(camera) {
                            await notifications.receive(event, camera: source, added: envelope.type == "add")
                        }
                        events = Array(([event] + events.filter { $0.id != event.id })
                            .sorted { $0.date > $1.date }.prefix(100))
                    }
                } onCancel: { socket.cancel(with: .goingAway, reason: nil) }
            } catch {
                if Task.isCancelled { return }
                eventState = "Reconnecting"
                socket.cancel(with: .goingAway, reason: nil)
                try? await Task.sleep(for: .seconds(wait))
                wait = min(wait * 2, 30)
            }
        }
    }

    func saveSnapshot(_ camera: Camera, package: Bool) async {
        guard let api, !saving else { return }
        saving = true
        defer { saving = false }
        do {
            let image = try await api.snapshot(for: camera, package: package)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.jpeg]
            let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
                .replacingOccurrences(of: ":", with: "-")
            let name = camera.name.replacingOccurrences(of: "/", with: "-")
            panel.nameFieldStringValue = "\(name) \(stamp).jpg"
            panel.canCreateDirectories = true
            if await panel.begin() == .OK, let url = panel.url {
                try image.write(to: url, options: .atomic)
            }
        } catch {
            snapshotError = error.localizedDescription
        }
    }
}
