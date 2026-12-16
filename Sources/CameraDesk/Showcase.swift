import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Renders the real Camera Desk view using generated footage for public screenshots.
@MainActor
enum Showcase {
    private enum SheetError: LocalizedError {
        case invalid
        var errorDescription: String? { "Choose a readable image with at least two pixels in each direction." }
    }

    static func sampleDesk(from source: URL) throws -> Desk {
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              let sheet = CGImageSourceCreateImageAtIndex(imageSource, 0, nil),
              sheet.width >= 2, sheet.height >= 2 else { throw SheetError.invalid }

        let desk = Desk()
        desk.showcaseIcon = NSImage(contentsOf: source.deletingLastPathComponent().appendingPathComponent("app-icon.png"))
        let cameras = [
            ("entry", "Front entry", "Doorbell"),
            ("driveway", "Driveway", "Outdoor camera"),
            ("yard", "Backyard", "Outdoor camera"),
            ("patio", "Side patio", "Outdoor camera")
        ]
        let data: [[String: Any]] = cameras.map { id, name, model in
            ["id": id, "name": name, "type": model, "state": "CONNECTED", "isMicEnabled": true,
             "micVolume": 65, "videoMode": "default", "hdrType": "Auto",
             "featureFlags": ["hasMic": true, "hasSpeaker": true]]
        }
        desk.cameras = try JSONDecoder().decode([Camera].self, from: JSONSerialization.data(withJSONObject: data))
        let width = sheet.width / 2
        let height = sheet.height / 2
        for (index, camera) in desk.cameras.enumerated() {
            let area = CGRect(x: index % 2 * width, y: index / 2 * height, width: width, height: height)
            guard let frame = sheet.cropping(to: area) else { throw SheetError.invalid }
            desk.showcaseFrames[camera.id] = frame
        }
        desk.version = "7.4"
        desk.eventState = "Connected"
        let now = 1_797_427_440_000.0
        let entries: [[String: Any]] = [
            ["id": "a", "type": "ring", "start": now - 120_000, "device": "entry"],
            ["id": "b", "type": "smartDetectZone", "start": now - 300_000, "device": "driveway", "smartDetectTypes": ["vehicle"]],
            ["id": "c", "type": "motion", "start": now - 780_000, "device": "yard"]
        ]
        desk.events = try JSONDecoder().decode([ProtectEvent].self, from: JSONSerialization.data(withJSONObject: entries))

        return desk
    }

    static func capture(from source: URL, to output: URL) throws {
        let desk = try sampleDesk(from: source)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for (index, filename) in ["01-camera-wall.png", "02-focus-talk.png", "03-live-activity.png"].enumerated() {
            desk.focus = index == 1 ? "entry" : nil
            try save(desk, activity: index == 2, to: output.appendingPathComponent(filename))
        }
    }

    private static func save(_ desk: Desk, activity: Bool, to url: URL) throws {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let root = LibraryView(desk: desk, activity: activity)
            .environment(\.colorScheme, .dark)
            .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
            .buttonStyle(.plain)
            .frame(width: bounds.width, height: bounds.height)
        let renderer = ImageRenderer(content: root)
        renderer.isOpaque = true
        guard let shot = renderer.cgImage,
              let color = CGColorSpace(name: CGColorSpace.sRGB),
              let flattened = CGContext(data: nil, width: shot.width, height: shot.height,
                                        bitsPerComponent: 8, bytesPerRow: shot.width * 4,
                                        space: color, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw DeskError.response
        }
        flattened.setFillColor(CGColor(gray: 0.08, alpha: 1))
        flattened.fill(bounds)
        flattened.draw(shot, in: bounds)
        guard let opaque = flattened.makeImage(),
              let image = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw DeskError.response
        }
        CGImageDestinationAddImage(image, opaque, nil)
        guard CGImageDestinationFinalize(image) else { throw DeskError.response }
    }
}
