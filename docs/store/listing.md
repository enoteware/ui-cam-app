# Camera Desk · Mac App Store materials

## Product-page fields

| Field | Copy |
| --- | --- |
| App name | Camera Desk |
| Subtitle | A local camera wall for Mac |
| Platform | macOS |
| Primary category | Utilities |
| Keywords | camera,unifi,protect,live view,doorbell,rtsp,home security,camera grid,local |
| Marketing URL | https://enoteware.github.io/ui-cam-app/ |
| Support URL | https://github.com/enoteware/ui-cam-app/issues |
| Privacy policy URL | https://enoteware.github.io/ui-cam-app/privacy.html |

**Promotional text**

See all your UniFi Protect cameras in one Mac window. Open a saved view, hold to talk, and choose which camera alerts appear on your Mac.

**Description**

Camera Desk gives your UniFi Protect cameras their own Mac window. See multiple live feeds in a grid, open a saved Protect view, or focus on one camera and save a snapshot.

Listen to one feed at a time. On cameras with a compatible speaker, hold to talk and release to return to listening. Choose whether to receive macOS notifications for doorbell rings, smart detections, and motion while Camera Desk is open.

Camera Desk connects directly to your Protect console on your local network. It keeps the local integration key in macOS Keychain and has no developer-operated service or telemetry.

Requires a compatible UniFi Protect console, a local Protect integration key, enabled camera streams, and macOS 14 or later. Camera Desk is an independent project, unaffiliated with Ubiquiti.

## Artwork and screenshot order

Use the [Camera Desk icon master](../assets/app-icon.png) in the app’s packaged icon asset. The Mac screenshot uploads are 1440 × 900, sRGB, and use generated sample camera scenes.

1. [Camera wall](01-camera-wall.png)
2. [Focused camera and talkback](02-focus-talk.png)
3. [Live activity](03-live-activity.png)

## Before App Store submission

This is a listing package for review. Apple requires a self-contained, sandboxed App Store build. The current GitHub build uses Homebrew FFmpeg and a Terminal pairing script. The Store distribution needs a bundled or native streaming implementation, in-app pairing, and a reviewable demo for Apple without access to private cameras. Confirm the distribution signing identity and bundle registration, then verify pricing, age rating, privacy disclosures, and all links in App Store Connect.
