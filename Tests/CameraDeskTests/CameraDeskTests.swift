import Darwin
import Foundation
import XCTest
@testable import CameraDesk

final class CameraDeskTests: XCTestCase {
    func testTalkbackDoesNotSendMicrophoneToPublicAddress() throws {
        let session = TalkbackSession(url: try XCTUnwrap(URL(string: "rtp://203.0.113.7:7004")),
                                      codec: "opus", samplingRate: 24_000)
        XCTAssertThrowsError(try session.encoderArguments(inputRate: 48_000))
    }

    func testOpusSendsRTPPackets() throws {
        let packet = try receivePacket(codec: "opus", sampleRate: 24_000)
        guard packet.count > 12 else { return XCTFail("FFmpeg did not send an RTP packet.") }
        XCTAssertEqual(packet[0] >> 6, 2)
    }

    func testAACSendsADTSFrames() throws {
        let packet = try receivePacket(codec: "aac", sampleRate: 22_050)
        guard packet.count > 7 else { return XCTFail("FFmpeg did not send an ADTS frame.") }
        XCTAssertEqual(packet[0], 0xff)
        XCTAssertEqual(packet[1] & 0xf0, 0xf0)
    }

    func testUnnamedCameraStillDecodes() throws {
        let data = Data(#"[{"id":"unnamed","name":null,"type":"UVC Test","state":"CONNECTED"},{"id":"named","name":"Porch","state":"CONNECTED"}]"#.utf8)
        let cameras = try JSONDecoder().decode([Camera].self, from: data)
        XCTAssertEqual(cameras.map(\.name), ["UVC Test", "Porch"])
    }

    func testNotificationsRecognizeProtectCameraEvents() throws {
        for (type, expected) in [("ring", CameraNotice.doorbell), ("motion", .motion),
                                 ("smartDetectZone", .detection), ("smartAudioDetect", .detection)] {
            let data = Data("{\"id\":\"test\",\"type\":\"\(type)\",\"start\":1800000000000,\"device\":\"camera\"}".utf8)
            let event = try JSONDecoder().decode(ProtectEvent.self, from: data)
            XCTAssertEqual(CameraNotice(event: event), expected)
            XCTAssertEqual(event.date.timeIntervalSince1970, 1_800_000_000)
        }
        let data = Data(#"{"id":"test","type":"reboot","device":"camera"}"#.utf8)
        XCTAssertNil(CameraNotice(event: try JSONDecoder().decode(ProtectEvent.self, from: data)))
    }

    private func receivePacket(codec: String, sampleRate: Int) throws -> [UInt8] {
        guard let ffmpeg = StreamProcess.ffmpeg else { throw XCTSkip("Install FFmpeg to run audio transport tests.") }
        let listener = socket(AF_INET, SOCK_DGRAM, 0)
        XCTAssertGreaterThanOrEqual(listener, 0)
        defer { close(listener) }
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        XCTAssertEqual(setsockopt(listener, SOL_SOCKET, SO_RCVTIMEO, &timeout,
                                  socklen_t(MemoryLayout<timeval>.size)), 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                XCTAssertEqual(Darwin.bind(listener, socketAddress, length), 0)
                XCTAssertEqual(getsockname(listener, socketAddress, &length), 0)
            }
        }

        let port = UInt16(bigEndian: address.sin_port)
        let url = try XCTUnwrap(URL(string: "rtp://127.0.0.1:\(port)"))
        let session = TalkbackSession(url: url, codec: codec, samplingRate: sampleRate)
        let process = Process()
        let input = Pipe()
        process.executableURL = ffmpeg
        process.arguments = try session.encoderArguments(inputRate: 48_000, allowLoopback: true)
        process.standardInput = input
        process.standardError = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        try input.fileHandleForWriting.write(contentsOf: Data(count: 48_000 * 4 / 4))
        try input.fileHandleForWriting.close()
        var buffer = [UInt8](repeating: 0, count: 1500)
        let count = buffer.withUnsafeMutableBytes {
            recv(listener, $0.baseAddress, $0.count, 0)
        }
        return Array(buffer.prefix(max(0, count)))
    }
}
