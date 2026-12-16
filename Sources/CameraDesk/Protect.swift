import Foundation
import Security

enum DeskError: LocalizedError {
    case setup, certificate, response, missingStream, media, noAudio, keychain(OSStatus)
    case api(Int)

    var errorDescription: String? {
        switch self {
        case .setup: "Camera Desk needs a Protect connection."
        case .certificate: "The console certificate changed. Reconnect using the setup script."
        case .response: "Protect returned an unexpected response."
        case .missingStream: "No live stream is enabled for this camera in Protect."
        case .media: "The live feed stopped. Check the camera connection and try again."
        case .noAudio: "This stream has no playable camera audio."
        case .keychain(let code): "macOS Keychain returned error \(code)."
        case .api(401), .api(403): "Protect rejected the API key or denied access."
        case .api(409): "This camera already has an active talkback session. Try again shortly."
        case .api(429): "Protect is busy. Try again in a few seconds."
        case .api(let code): "The Protect request failed (HTTP \(code))."
        }
    }
}

struct Connection: Codable, Sendable {
    let host: String
    let certificate: Data
    let certificateName: String
    let key: String

    private static var item: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "dev.noteware.CameraDesk.Connection",
         kSecAttrAccount as String: "Protect"]
    }

    static func load() throws -> Self {
        var query = item
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound { throw DeskError.setup }
        guard status == errSecSuccess, let data = value as? Data else { throw DeskError.keychain(status) }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    static func save(_ data: Data) throws {
        let profile = try JSONDecoder().decode(Self.self, from: data)
        let address = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")
        guard !profile.host.isEmpty, !profile.certificateName.isEmpty,
              profile.host.unicodeScalars.allSatisfy(address.contains),
              profile.certificateName.unicodeScalars.allSatisfy(address.contains),
              !profile.key.isEmpty, !profile.key.contains(where: \.isNewline),
              SecCertificateCreateWithData(nil, profile.certificate as CFData) != nil else {
            throw DeskError.setup
        }
        var newItem = item
        newItem[kSecValueData as String] = data
        let added = SecItemAdd(newItem as CFDictionary, nil)
        if added == errSecDuplicateItem {
            let status = SecItemUpdate(item as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            guard status == errSecSuccess else { throw DeskError.keychain(status) }
        } else if added != errSecSuccess {
            throw DeskError.keychain(added)
        }
    }
}

struct Camera: Decodable, Identifiable, Sendable {
    struct Features: Decodable, Sendable {
        let hasMic: Bool?
        let hasSpeaker: Bool?
        let hasHdr: Bool?
        let supportFullHdSnapshot: Bool?
        let smartDetectTypes: [String]?
        let smartDetectAudioTypes: [String]?
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, state, isMicEnabled, micVolume, videoMode, hdrType, hasPackageCamera, featureFlags
        case rawName = "name"
    }

    let id: String
    private let rawName: String?
    let type: String?
    let state: String
    let isMicEnabled: Bool?
    let micVolume: Double?
    let videoMode: String?
    let hdrType: String?
    let hasPackageCamera: Bool?
    let featureFlags: Features?

    var name: String {
        if let rawName, !rawName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return rawName }
        return type ?? "Camera"
    }
    var online: Bool { state == "CONNECTED" }
    var audio: Bool { featureFlags?.hasMic != false && isMicEnabled != false && micVolume != 0 }
}

struct ProtectView: Decodable, Identifiable {
    struct Slot: Decodable { let cameras: [String] }
    let id: String
    let name: String
    let slots: [Slot]
}

struct ProtectEvent: Decodable, Identifiable {
    let id: String
    let type: String
    let start: Double?
    let end: Double?
    let device: String?
    let smartDetectTypes: [String]?
    let metadata: Metadata?

    struct Metadata: Decodable {
        let detectedThumbnails: [Thumbnail]?
    }

    struct Thumbnail: Decodable { let type: String? }

    var date: Date { Date(timeIntervalSince1970: (start ?? Date().timeIntervalSince1970 * 1000) / 1000) }
    var label: String {
        let detections = smartDetectTypes ?? metadata?.detectedThumbnails?.compactMap(\.type) ?? []
        if !detections.isEmpty { return detections.map(\.capitalized).joined(separator: ", ") }
        switch type {
        case "ring": return "Doorbell"
        case "motion": return "Motion"
        case "smartDetectZone", "smartDetectLine": return "Smart detection"
        default:
            return type.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression).capitalized
        }
    }
}

enum Quality: String, CaseIterable, Identifiable {
    case auto, low, medium, high, package
    var id: Self { self }
    var label: String { rawValue.capitalized }

    func stream(in urls: [String: URL], focused: Bool) -> URL? {
        switch self {
        case .auto:
            let order = focused ? ["high", "medium", "low"] : ["low", "medium", "high"]
            return order.lazy.compactMap { urls[$0] }.first
        default:
            return urls[rawValue]
        }
    }
}

private final class ConsoleTrust: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let profile: Connection
    init(_ profile: Connection) { self.profile = profile }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              space.host.caseInsensitiveCompare(profile.host) == .orderedSame,
              let trust = space.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first,
              SecCertificateCopyData(leaf) as Data == profile.certificate else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

final class ProtectAPI: Sendable {
    let profile: Connection
    let caURL: URL
    private let session: URLSession

    init(_ profile: Connection) throws {
        self.profile = profile
        let options = URLSessionConfiguration.ephemeral
        options.timeoutIntervalForRequest = 12
        options.timeoutIntervalForResource = 25
        options.urlCache = nil
        options.connectionProxyDictionary = [:]
        session = URLSession(configuration: options, delegate: ConsoleTrust(profile), delegateQueue: nil)

        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true)
            .appendingPathComponent("Camera Desk", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        caURL = support.appendingPathComponent("console.pem")
        let pem = "-----BEGIN CERTIFICATE-----\n" + profile.certificate.base64EncodedString(options: .lineLength64Characters)
            + "\n-----END CERTIFICATE-----\n"
        try pem.write(to: caURL, atomically: true, encoding: .utf8)
    }

    deinit { session.invalidateAndCancel() }

    private func request(_ parts: [String], query: [URLQueryItem] = [], socket: Bool = false) -> URLRequest {
        var address = URLComponents()
        address.scheme = socket ? "wss" : "https"
        address.host = profile.host
        address.path = "/proxy/protect/integration/v1/" + parts.joined(separator: "/")
        address.queryItems = query.isEmpty ? nil : query
        var request = URLRequest(url: address.url!)
        request.setValue(profile.key, forHTTPHeaderField: "X-API-Key")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func read(_ request: URLRequest) async throws -> Data {
        do {
            for attempt in 0...1 {
                let (data, response) = try await session.data(for: request)
                guard let response = response as? HTTPURLResponse else { throw DeskError.response }
                if response.statusCode == 429 && request.httpMethod == "GET" && attempt == 0 {
                    let retry = Double(response.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 3
                    try await Task.sleep(for: .seconds(min(max(retry, 1), 10)))
                    continue
                }
                guard (200..<300).contains(response.statusCode) else { throw DeskError.api(response.statusCode) }
                return data
            }
            throw DeskError.api(429)
        } catch let error as URLError where [.serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
                                             .secureConnectionFailed, .cancelled].contains(error.code) && !Task.isCancelled {
            throw DeskError.certificate
        }
    }

    func cameras() async throws -> [Camera] {
        try JSONDecoder().decode([Camera].self, from: await read(request(["cameras"])))
    }

    func version() async throws -> String {
        struct Info: Decodable { let applicationVersion: String }
        return try JSONDecoder().decode(Info.self, from: await read(request(["meta", "info"]))).applicationVersion
    }

    func liveViews() async throws -> [ProtectView] {
        try JSONDecoder().decode([ProtectView].self, from: await read(request(["liveviews"])))
    }

    func streams(for id: String) async throws -> [String: URL] {
        let urls = try JSONDecoder().decode([String: URL?].self, from: await read(request(["cameras", id, "rtsps-stream"])))
        return urls.compactMapValues { url in
            guard let url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  parts.scheme == "rtsps", parts.host != nil, parts.port == 7441,
                  parts.user == nil, parts.password == nil, !parts.path.isEmpty,
                  !url.absoluteString.contains("'"), !url.absoluteString.contains(where: \.isNewline) else { return nil }
            // The console may advertise its local DNS name even when paired by address.
            parts.host = profile.host
            return parts.url
        }
    }

    func talkback(for camera: Camera) async throws -> TalkbackSession {
        var request = request(["cameras", camera.id, "talkback-session"])
        request.httpMethod = "POST"
        return try JSONDecoder().decode(TalkbackSession.self, from: await read(request))
    }

    func snapshot(for camera: Camera, package: Bool = false) async throws -> Data {
        var request = request(["cameras", camera.id, "snapshot"], query: [
            URLQueryItem(name: "highQuality", value: camera.featureFlags?.supportFullHdSnapshot == false ? "false" : "true"),
            URLQueryItem(name: "channel", value: package ? "package" : "main")
        ])
        request.setValue("image/jpeg", forHTTPHeaderField: "Accept")
        let data = try await read(request)
        guard data.starts(with: [0xff, 0xd8]) else { throw DeskError.response }
        return data
    }

    func events() -> URLSessionWebSocketTask {
        let task = session.webSocketTask(with: request(["subscribe", "events"], socket: true))
        task.resume()
        return task
    }
}

extension URLSessionWebSocketTask {
    func awaitPong() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sendPing { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            }
        }
    }
}
