import AppKit
import SwiftUI
import UserNotifications

enum CameraNotice: String, CaseIterable {
    case doorbell, detection, motion

    init?(event: ProtectEvent) {
        switch event.type {
        case "ring": self = .doorbell
        case "motion": self = .motion
        case let type where type.lowercased().hasPrefix("smart"): self = .detection
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .doorbell: "Doorbell rings"
        case .detection: "Smart detections"
        case .motion: "Motion"
        }
    }

    var enabled: Bool { UserDefaults.standard.object(forKey: setting) as? Bool ?? (self != .motion) }
    var setting: String { "cameraNotice." + rawValue }
}

@MainActor
final class CameraNotifications {
    static let enabled = "cameraNotice.enabled"
    static let sound = "cameraNotice.sound"
    private var recent: [String: Date] = [:]
    private var delivered: [String: Date] = [:]

    func receive(_ event: ProtectEvent, camera: Camera, added: Bool, now: Date = .now) async {
        guard UserDefaults.standard.bool(forKey: Self.enabled), added,
              let kind = CameraNotice(event: event), kind.enabled,
              let start = event.start,
              abs(Date(timeIntervalSince1970: start / 1_000).timeIntervalSince(now)) < 60 else { return }

        // Updated events and brief reconnects can repeat the same detection.
        delivered = delivered.filter { now.timeIntervalSince($0.value) < 120 }
        recent = recent.filter { now.timeIntervalSince($0.value) < 10 }
        let key = camera.id + ":" + kind.rawValue
        guard delivered[event.id] == nil, kind == .doorbell || recent[key] == nil else { return }
        delivered[event.id] = now
        recent[key] = now
        try? await Self.send(title: event.label, body: camera.name, cameraID: camera.id, id: event.id)
    }

    static func send(title: String, body: String, cameraID: String? = nil, id: String = UUID().uuidString) async throws {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let cameraID {
            content.threadIdentifier = cameraID
            content.userInfo = ["camera": cameraID]
        }
        if UserDefaults.standard.object(forKey: sound) as? Bool ?? true {
            content.sound = .default
        }
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}

extension Notification.Name {
    static let openProtectCamera = Notification.Name("CameraDesk.OpenCamera")
}

final class CameraDeskDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        completion([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completion: @escaping () -> Void) {
        if let cameraID = response.notification.request.content.userInfo["camera"] as? String {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .openProtectCamera, object: cameraID)
            }
        }
        completion()
    }
}

struct NotificationSettings: View {
    @AppStorage(CameraNotifications.enabled) private var enabled = false
    @AppStorage(CameraNotice.doorbell.setting) private var rings = true
    @AppStorage(CameraNotice.detection.setting) private var detections = true
    @AppStorage(CameraNotice.motion.setting) private var motion = false
    @AppStorage(CameraNotifications.sound) private var sound = true
    @State private var status = UNAuthorizationStatus.notDetermined
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Camera notifications").font(.headline)
            Toggle("Notify while Camera Desk is open", isOn: $enabled)
            if enabled {
                Divider()
                if status == .denied {
                    Text("Allow Camera Desk in System Settings → Notifications.").font(.callout)
                    Button("Open Notification Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                } else {
                    Toggle(CameraNotice.doorbell.label, isOn: $rings)
                    Toggle(CameraNotice.detection.label, isOn: $detections)
                    Toggle(CameraNotice.motion.label, isOn: $motion)
                    Toggle("Play a sound", isOn: $sound)
                    Button("Send Test Notification") {
                        Task {
                            do {
                                try await CameraNotifications.send(title: "Camera Desk", body: "Camera notifications are ready.")
                                message = nil
                            } catch {
                                message = "macOS could not deliver the test notification."
                            }
                        }
                    }.disabled(status != .authorized && status != .provisional)
                }
                if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
            }
        }
        .padding(16).frame(width: 286, alignment: .leading)
        .task {
            await update()
        }
        .onChange(of: enabled) { _, active in
            if active { Task { await update() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await update(request: false) }
        }
    }

    private func update(request: Bool = true) async {
        let center = UNUserNotificationCenter.current()
        status = await center.notificationSettings().authorizationStatus
        if request && enabled && status == .notDetermined {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                message = "macOS could not request notification permission."
            }
            status = await center.notificationSettings().authorizationStatus
        }
    }
}
