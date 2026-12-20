<p align="center">
  <img src="docs/shield-hub-tv.png" width="100%" alt="Shield Hub TV · One screen shared across three rooms">
</p>

<h1 align="center">Shield Hub TV</h1>
<p align="center"><b>Watch the same Shield in several rooms.</b></p>
<p align="center">Native Android TV client for <a href="https://github.com/jgcmurcia/shieldhub">Shield Hub</a>. Share one capture on your local network and choose who can use the remote.</p>
<p align="center">
  <a href="https://github.com/jgcmurcia/shieldhub_app/releases/latest/download/ShieldHub-TV.apk"><img src="docs/download-apk.svg" alt="Download the signed APK" width="315"></a>
</p>
<p align="center">
  <a href="https://github.com/jgcmurcia/shieldhub_app/releases/latest/download/ShieldHub-TV.apk"><b>ShieldHub-TV.apk</b></a> ·
  <a href="https://github.com/jgcmurcia/shieldhub_app/releases/latest">Release notes</a> ·
  <a href="https://github.com/jgcmurcia/shieldhub_app/releases/latest/download/SHA256SUMS">SHA-256</a> ·
  <a href="https://github.com/jgcmurcia/shieldhub_app/actions/workflows/tv.yml">Builds</a> ·
  <a href="README.md">Español</a>
</p>

## Get started

<a href="https://github.com/jgcmurcia/shieldhub_app/releases/latest/download/ShieldHub-TV.apk"><img align="right" src="docs/descarga.svg" width="180" alt="Scan for the latest signed APK"></a>

1. Press **Download APK** or scan the QR code. No GitHub account is required. Copy the file to your Android TV device over USB or your local network.
2. Install the file, then launch Shield Hub TV. The current interface is in Spanish.
3. Enter the HTTPS origin used by your [Shield Hub 0.4.0 server](https://github.com/jgcmurcia/shieldhub/releases/tag/v0.4.0). A bare IP address uses port 8097.

<br clear="right">

You need an NVIDIA Shield running the source content, a local Shield Hub server and an Android TV 6.0 or newer receiver. The app does not supply channels or request provider credentials. All viewers see the same picture, possibly with slightly different delays.

## Verify the server

Before entering credentials, check the SHA-256 fingerprint on screen against the server certificate. With the official Docker setup, run the following command on the host.

```bash
sudo openssl x509 -in /srv/docker/shieldhub-live/tls/server.crt -noout -fingerprint -sha256
```

Only accept a matching fingerprint. Use one guest account per room to prevent accidental control changes. Sign in with the second factor if enabled. Choose **Ver en directo** on the first receiver and **Unirme al directo** on the second one.

## Playback

| Action | Result |
|---|---|
| Directo | Low-latency H.264 playback using MediaCodec. Video only in this version. |
| HLS | Media3 compatibility mode. Can join existing HLS audio if permitted. |
| Back | Leave playback on this receiver only. |
| Volume | Adjust the local receiver. |
| D-pad, OK, channel, play/pause | Control the shared Shield if the server grants remote access. |

The first viewer picks the transport. Up to eight viewers can share it. Stop all viewers to change the transport. Starting a new capture from this app leaves sound on the Shield. This build does not enable simultaneous audio output.

The owner can use private mode or end a viewing session. Passwords are never saved. Session credentials are encrypted via Android Keystore when available and otherwise held in memory. Do not expose the server to the public Internet. Protected apps may block capture.

[Build instructions](docs/BUILD.md) · [Report an issue](https://github.com/jgcmurcia/shieldhub_app/issues/new)

An independent project. The cover illustration depicts the multi-room concept.
