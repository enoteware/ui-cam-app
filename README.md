# Camera Desk

Camera Desk is an open-source SwiftUI camera wall for UniFi Protect. It connects to your console on your local network.

- Switch between an adjustable grid and a single camera. Saved Protect views supply camera groups and ordering.
- Listen to one camera at a time. In the focused view, hold **Hold to talk** to transmit to a camera that reports a speaker. Release to stop and resume listening.
- Choose live stream quality, save JPEG snapshots, and see incoming Protect events.
- Use the bell button to turn on macOS notifications for doorbell rings, smart detections, or motion. Alerts are local to the Mac and require Camera Desk to be running.

## Install from source

You’ll need macOS 14 or newer, a Swift toolchain (Xcode or its Command Line Tools), Python 3, and a current Homebrew FFmpeg build with RTSP certificate verification. The installer builds an ad-hoc-signed app in your user's Applications folder.

```sh
brew install ffmpeg
git clone https://github.com/enoteware/ui-cam-app.git
cd ui-cam-app
scripts/install.sh
```

1. In the Protect web interface, open **Settings → Control Plane → Integrations** and create a local API key. Enable **RTSPS** in each camera’s settings under **Advanced** if its streams are off.
2. Run `scripts/connect.sh YOUR_CONSOLE_IP` with the private IPv4 address of the console running Protect. Confirm the displayed certificate fingerprint belongs to your console. You can also supply a known fingerprint with `--fingerprint`. Paste the local key at the hidden prompt. The app stores it in macOS Keychain.
3. Open **Camera Desk** from your user’s Applications folder, or run `open "$HOME/Applications/Camera Desk.app"`. Allow Local Network access if macOS asks. Microphone and notification permissions are requested when you use those features.

The console needs to be reachable on TCP 443 and 7441. Talkback sends audio to the private camera address and UDP port returned by Protect, normally port 7004. It supports the negotiated Opus/RTP and AAC/ADTS formats. Check that your Mac has a working microphone and can reach your camera VLAN. The Mac microphone is active only while transmitting. Camera Desk stops talking when it loses focus or reaches 30 seconds.

Protect provides recording history and camera administration. Camera Desk keeps footage in memory during playback and writes it to disk when you save a snapshot. It neither sends telemetry nor requires a cloud account. This independent project is unaffiliated with Ubiquiti.

## Work on it

Open `Package.swift` in Xcode or run `swift build` and `swift test`. The bundled app is needed to test macOS permissions and notifications. If you rebuild often and have an Apple signing identity, set `CAMERA_DESK_SIGN_IDENTITY` before installing to keep a consistent signing identity. macOS may ask you to authorize Keychain access again after an ad-hoc-signed update. To check a paired install against a live console:

```sh
"$HOME/Applications/Camera Desk.app/Contents/MacOS/CameraDesk" --verify
```

The check retrieves camera and view metadata, connects to the event socket, decodes a frame and available audio from each connected camera, and validates a JPEG. It prints counts and keeps the media in memory.

MIT licensed. Contributions and reports about camera model or firmware compatibility are welcome. Remove camera names, addresses, keys, and footage from bug reports.
