import SwiftUI

private let mint = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.43, green: 0.89, blue: 0.71, alpha: 1)
        : NSColor(srgbRed: 0.02, green: 0.40, blue: 0.29, alpha: 1)
})

private let bundleIcon = Bundle.main.url(forResource: "CameraDesk", withExtension: "icns")
    .flatMap(NSImage.init(contentsOf:))

struct LibraryView: View {
    @Bindable var desk: Desk
    @State private var showActivity: Bool
    @State private var showNotifications = false
    @State private var showDetails = false

    init(desk: Desk, activity: Bool = false) {
        _desk = Bindable(wrappedValue: desk)
        _showActivity = State(initialValue: activity)
    }

    private var isShowcase: Bool { !desk.showcaseFrames.isEmpty }
    private var selected: Camera? { desk.focus.flatMap(desk.camera) }
    private var availableQualities: [Quality] {
        guard let selected else { return [.auto, .low, .medium, .high] }
        return Quality.allCases.filter { $0 == .auto || desk.urls[selected.id]?[$0.rawValue] != nil }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 205)
            Divider()
            VStack(spacing: 0) {
                header
                Divider()
                if let error = desk.error {
                    HStack {
                        Label(error, systemImage: "exclamationmark.circle").font(.callout)
                        Spacer()
                        Button("Retry") { Task { await desk.refresh() } }
                    }.padding(12).background(.orange.opacity(0.14))
                }
                HStack(spacing: 0) {
                    monitor
                    if showActivity || (showDetails && selected != nil) {
                        Divider()
                        if showActivity { activity.frame(width: 254) }
                        else if let selected { details(selected).frame(width: 254) }
                    }
                }
                Divider()
                footer
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(mint)
        .task { await desk.refresh() }
        .task(id: desk.api != nil) { await desk.watchEvents() }
        .task(id: desk.audioURL) { await desk.playAudio() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            desk.talkback.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: .openProtectCamera)) { message in
            if let id = message.object as? String, let camera = desk.camera(id) { focus(camera) }
        }
        .onDisappear { desk.talkback.stop() }
        .onChange(of: desk.volume) { _, volume in desk.speaker.volume(volume) }
        .alert("Snapshot could not be saved", isPresented: Binding(
            get: { desk.snapshotError != nil }, set: { if !$0 { desk.snapshotError = nil } }
        )) {
            Button("OK", role: .cancel) { desk.snapshotError = nil }
        } message: {
            Text(desk.snapshotError ?? "")
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 9) {
                if let icon = desk.showcaseIcon ?? bundleIcon {
                    Image(nsImage: icon).resizable().frame(width: 31, height: 31)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "video.circle.fill").foregroundStyle(mint).font(.system(size: 31))
                        .accessibilityHidden(true)
                }
                Text("Camera Desk").font(.system(size: 17, weight: .semibold, design: .rounded))
            }.padding(.horizontal, 5)

            scroll {
                VStack(alignment: .leading, spacing: 21) {
                    VStack(alignment: .leading, spacing: 3) {
                        sectionTitle("Views")
                        sidebarButton("All cameras", icon: "square.grid.2x2", active: desk.focus == nil && desk.viewID == nil) {
                            desk.selectView(nil)
                        }
                        .keyboardShortcut("1", modifiers: .command)
                        ForEach(desk.liveViews) { view in
                            sidebarButton(view.name, icon: "rectangle.split.2x2", active: desk.viewID == view.id && desk.focus == nil) {
                                desk.selectView(view.id)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        sectionTitle("Cameras")
                        ForEach(desk.cameras) { camera in
                            sidebarButton(camera.name, icon: "video", active: desk.focus == camera.id, online: camera.online) {
                                focus(camera)
                            }
                        }
                    }
                }
            }

            HStack(spacing: 7) {
                Circle().fill(desk.cameras.isEmpty ? Color.secondary : mint).frame(width: 6, height: 6)
                Text(desk.version.isEmpty ? "UniFi Protect" : "Protect \(desk.version)")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }.padding(.horizontal, 6)
        }
        .padding(14)
        .background(.regularMaterial)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1.2)
            .foregroundStyle(.secondary).padding(.leading, 8).padding(.bottom, 5)
    }

    private func sidebarButton(_ title: String, icon: String, active: Bool, online: Bool? = nil,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon).frame(width: 17).foregroundStyle(active ? mint : .secondary)
                Text(title).lineLimit(1)
                Spacer(minLength: 4)
                if let online {
                    Circle().fill(online ? mint : Color.orange).frame(width: 5, height: 5)
                        .accessibilityLabel(online ? "Connected" : "Offline")
                }
            }
            .font(.system(size: 12, weight: active ? .semibold : .regular))
            .padding(.horizontal, 8).padding(.vertical, 8)
            .background(active ? mint.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func scroll<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if isShowcase {
            content().frame(maxHeight: .infinity, alignment: .top)
        } else {
            ScrollView { content() }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if selected != nil {
                Button { desk.show(nil) } label: { Image(systemName: "chevron.left") }
                    .help("Back to grid").accessibilityLabel("Back to grid").keyboardShortcut(.escape, modifiers: [])
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(selected?.name ?? desk.liveViews.first { $0.id == desk.viewID }?.name ?? "All cameras")
                    .font(.system(size: 23, weight: .semibold, design: .rounded)).lineLimit(1)
                Text(selected?.type ?? "\(desk.listedCameras.filter(\.online).count) of \(desk.listedCameras.count) connected")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            if isShowcase {
                if selected == nil {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.grid.1x2")
                        Image(systemName: "square.grid.2x2").foregroundStyle(mint)
                        Image(systemName: "square.grid.3x3")
                    }.padding(6).background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
                }
                Label("Auto", systemImage: "chevron.up.chevron.down").font(.caption)
                    .padding(5).background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
            } else {
                if selected == nil {
                    Picker("Grid columns", selection: $desk.columns) {
                        Image(systemName: "rectangle.grid.1x2").accessibilityLabel("One column").tag(1)
                        Image(systemName: "square.grid.2x2").accessibilityLabel("Two columns").tag(2)
                        Image(systemName: "square.grid.3x3").accessibilityLabel("Three columns").tag(3)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 108).help("Grid columns")
                }
                Picker("Stream quality", selection: $desk.quality) {
                    ForEach(availableQualities) { Text($0.label).tag($0) }
                }.labelsHidden().frame(width: 86).help("Stream quality")
            }
            Button {
                desk.paused.toggle()
            } label: {
                Image(systemName: desk.paused ? "play.fill" : "pause.fill")
            }.help(desk.paused ? "Resume feeds" : "Pause feeds")
                .accessibilityLabel(desk.paused ? "Resume feeds" : "Pause feeds")

            Button {
                Task { await desk.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }.help("Reload cameras").accessibilityLabel("Reload cameras").keyboardShortcut("r")
                .disabled(desk.loading)
            Button {
                showActivity.toggle()
                showDetails = false
            } label: {
                Image(systemName: showActivity ? "waveform.circle.fill" : "waveform")
            }.help("Live activity").accessibilityLabel("Live activity")
            Button {
                showNotifications.toggle()
            } label: {
                Image(systemName: "bell")
            }.help("Camera notifications").accessibilityLabel("Camera notifications")
                .popover(isPresented: $showNotifications, arrowEdge: .bottom) {
                    NotificationSettings()
                }
        }.padding(.horizontal, 16).padding(.vertical, 13)
    }

    @ViewBuilder private var monitor: some View {
        if let selected {
            VStack(spacing: 12) {
                cameraCard(selected, large: true)
                    .frame(maxHeight: .infinity)
            }.padding(14)
        } else if desk.listedCameras.isEmpty {
            VStack(spacing: 12) {
                if desk.loading { ProgressView().controlSize(.small) }
                Image(systemName: "video.slash").font(.system(size: 34, weight: .light)).foregroundStyle(.secondary)
                Text(desk.loading ? "Connecting to Protect" : "No cameras in this view").font(.headline)
                if StreamProcess.ffmpeg == nil {
                    Text("Install or update Homebrew FFmpeg to play live feeds.").foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { proxy in
                let proposed = max(1, Int(proxy.size.width / 245))
                let count = min(desk.columns, proposed)
                let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
                scroll {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(desk.listedCameras) { camera in
                            cameraCard(camera, large: false)
                        }
                    }.padding(14)
                }
            }
        }
    }

    private func cameraCard(_ camera: Camera, large: Bool) -> some View {
        let stream = desk.quality.stream(in: desk.urls[camera.id] ?? [:], focused: large)
        let message: String = if desk.paused { "Paused" }
            else if !camera.online { "Camera offline" }
            else if StreamProcess.ffmpeg == nil { "Install or update Homebrew FFmpeg" }
            else if desk.loading && stream == nil { "Connecting" }
            else if let error = desk.streamErrors[camera.id], stream == nil { error }
            else if desk.urls[camera.id]?.isEmpty == true { "Enable a live stream in Protect" }
            else if stream == nil { "Quality unavailable" }
            else { "Connecting" }
        return VStack(spacing: 0) {
            Group {
                if let sample = desk.showcaseFrames[camera.id] {
                    Image(decorative: sample, scale: 1).resizable().scaledToFit()
                } else {
                    FrameView(api: desk.api, stream: desk.paused || !camera.online ? nil : stream,
                              label: message, large: large, reload: desk.reloadID)
                }
            }
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: large ? .infinity : nil)
                .background(.black)
                .onTapGesture(count: 2) { if !large { focus(camera) } }
            HStack(spacing: 8) {
                Circle().fill(camera.online ? mint : Color.orange).frame(width: 6, height: 6)
                Button(camera.name) { if !large { focus(camera) } }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    .disabled(large)
                Spacer(minLength: 4)
                Button {
                    desk.toggleAudio(camera.id)
                } label: {
                    Image(systemName: desk.listening == camera.id ? "speaker.wave.2.fill" : "speaker.slash")
                        .foregroundStyle(desk.listening == camera.id ? mint : .secondary)
                }.help(desk.listening == camera.id ? "Mute camera" : "Listen to camera")
                    .accessibilityLabel(desk.listening == camera.id ? "Mute \(camera.name)" : "Listen to \(camera.name)")
                    .disabled(!camera.audio || stream == nil || desk.paused || !camera.online)
                if large && camera.featureFlags?.hasSpeaker == true {
                    talkControl(camera)
                }
                Button {
                    Task { await desk.saveSnapshot(camera, package: large && desk.quality == .package) }
                } label: {
                    Image(systemName: "camera")
                }.help("Save snapshot").accessibilityLabel("Save snapshot from \(camera.name)")
                    .disabled(desk.saving || !camera.online)
                Button {
                    if large {
                        showDetails.toggle()
                        showActivity = false
                    } else {
                        focus(camera)
                    }
                } label: {
                    Image(systemName: large ? "info.circle" : "arrow.up.left.and.arrow.down.right")
                }.help(large ? "Camera details" : "Focus camera")
                    .accessibilityLabel(large ? "Camera details" : "Focus \(camera.name)")
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary).allowsHitTesting(false) }
    }

    private func talkControl(_ camera: Camera) -> some View {
        let transmitting = desk.talkback.cameraID == camera.id
        return Label(transmitting ? "Talking" : "Hold to talk", systemImage: transmitting ? "mic.fill" : "mic")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(transmitting ? Color.red.opacity(0.2) : Color.secondary.opacity(0.1),
                        in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(transmitting ? Color.red : .primary)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0, maximumDistance: 30, perform: {}, onPressingChanged: { down in
                if down, let api = desk.api, camera.online, !desk.paused {
                    desk.talkback.start(camera, api: api)
                } else {
                    desk.talkback.stop()
                }
            })
            .help("Hold to speak through this camera. Release to stop.")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(transmitting ? "Stop talking" : "Talk through camera")
            .accessibilityHint("Activates the microphone for up to 30 seconds. Activate again to stop.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                if transmitting {
                    desk.talkback.stop()
                } else if let api = desk.api, camera.online, !desk.paused {
                    desk.talkback.start(camera, api: api)
                }
            }
            .opacity(camera.online && !desk.paused ? 1 : 0.45)
    }

    private func focus(_ camera: Camera) {
        desk.show(camera.id)
        if !availableQualities.contains(desk.quality) { desk.quality = .auto }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let talkError = desk.talkback.error, selected != nil {
                Label(talkError, systemImage: "mic.slash").foregroundStyle(.orange)
                Button { desk.talkback.error = nil } label: { Image(systemName: "xmark.circle") }.buttonStyle(.plain)
            } else if desk.talkback.cameraID != nil {
                Label(desk.talkback.sending ? "Microphone live" : "Connecting microphone", systemImage: "mic.fill")
                    .foregroundStyle(.red)
            } else if let audioError = desk.audioError {
                Label(audioError, systemImage: "speaker.slash").foregroundStyle(.orange)
                Button { desk.audioError = nil } label: { Image(systemName: "xmark.circle") }.buttonStyle(.plain)
            } else if let id = desk.listening, let camera = desk.camera(id) {
                Label("\(desk.audioState) · \(camera.name)", systemImage: "speaker.wave.2").foregroundStyle(mint)
                Slider(value: $desk.volume, in: 0...1).frame(width: 90).accessibilityLabel("Listening volume")
                Button("Mute") { desk.toggleAudio(id) }.buttonStyle(.plain)
            } else {
                Label("Audio muted", systemImage: "speaker.slash").foregroundStyle(.secondary)
            }
            Spacer()
            if desk.loading { ProgressView().controlSize(.small) }
            if desk.saving { Text("Saving snapshot…").foregroundStyle(.secondary) }
        }.font(.caption).padding(.horizontal, 16).frame(height: 35)
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Live activity").font(.headline)
            Label(desk.eventState, systemImage: desk.eventState == "Connected" ? "dot.radiowaves.left.and.right" : "clock")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            if desk.events.isEmpty {
                Text("Waiting for camera events").font(.callout).foregroundStyle(.secondary)
            } else {
                scroll {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(desk.events) { event in
                            let camera = event.device.flatMap(desk.camera)
                            Button {
                                if let camera { focus(camera) }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(event.label).font(.callout.weight(.semibold))
                                        Spacer()
                                        Text(event.date, style: .time).font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                                    }
                                    Text(camera?.name ?? "Protect").font(.caption).foregroundStyle(.secondary)
                                }.padding(.vertical, 8).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(camera == nil)
                            Divider()
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }.padding(14).frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func details(_ camera: Camera) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                Text("Camera details").font(.headline)
                Divider()
                detail("Model", camera.type)
                detail("Status", camera.state.capitalized)
                detail("Video mode", camera.videoMode?.capitalized)
                detail("HDR", camera.hdrType?.capitalized)
                detail("Microphone", camera.featureFlags?.hasMic == false ? "Unavailable" : camera.isMicEnabled.map { $0 ? "Enabled" : "Disabled" })
                detail("Input level", camera.micVolume.map { "\(Int($0))%" })
                detail("Speaker", camera.featureFlags?.hasSpeaker.map { $0 ? "Available" : "Unavailable" })
                detail("Package camera", camera.hasPackageCamera.map { $0 ? "Available" : "Unavailable" })
                if let features = camera.featureFlags {
                    detail("Object detection", features.smartDetectTypes?.map(\.capitalized).joined(separator: ", "))
                    detail("Sound detection", features.smartDetectAudioTypes?.joined(separator: ", "))
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
        }
    }

    @ViewBuilder private func detail(_ name: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.callout)
            }
        }
    }
}

private struct FrameView: View {
    let api: ProtectAPI?
    let stream: URL?
    let label: String
    let large: Bool
    let reload: UUID
    @State private var frame: CGImage?
    @State private var failed = false
    @State private var retry = UUID()
    private struct Playback: Equatable {
        let stream: URL?
        let large: Bool
        let reload: UUID
        let retry: UUID
    }

    var body: some View {
        ZStack {
            Color.black
            if let frame, stream != nil {
                Image(decorative: frame, scale: 1)
                    .resizable().aspectRatio(contentMode: .fit).accessibilityHidden(true)
            } else {
                VStack(spacing: 8) {
                    if stream != nil && !failed {
                        ProgressView().controlSize(.small).tint(.white.opacity(0.76))
                    } else {
                        Image(systemName: "video.slash").font(.title3)
                    }
                    Text(failed ? "Feed disconnected" : label).font(.caption).multilineTextAlignment(.center)
                    if failed {
                        Button("Retry feed") { retry = UUID() }.buttonStyle(.bordered)
                    }
                }.padding(12).foregroundStyle(.white.opacity(0.76))
            }
        }
        .task(id: Playback(stream: stream, large: large, reload: reload, retry: retry)) { await play() }
    }

    @MainActor private func play() async {
        failed = false
        frame = nil
        guard let api, let stream, !Task.isCancelled else { return }
        let size = large ? CGSize(width: 1280, height: 720) : CGSize(width: 640, height: 360)
        for attempt in 0...2 {
            do {
                let decoder = try StreamProcess(api: api, stream: stream, audio: false, size: size, fps: large ? 20 : 12)
                try await withTaskCancellationHandler {
                    while !Task.isCancelled {
                        let worker = Task.detached { try decoder.videoFrame(size: size) }
                        guard let image = try await worker.value else { break }
                        if !Task.isCancelled { frame = image }
                    }
                } onCancel: { decoder.stop() }
            } catch { }
            guard !Task.isCancelled else { return }
            frame = nil
            if attempt < 2 { try? await Task.sleep(for: .seconds(2 + attempt * 2)) }
            guard !Task.isCancelled else { return }
        }
        failed = true
    }
}
