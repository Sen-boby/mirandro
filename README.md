# Mirandro

Mirandro is a lightweight, native SwiftUI macOS GUI for [`scrcpy`](https://github.com/Genymobile/scrcpy). Built with pure Swift and no Electron or Xcode project overhead, it turns `scrcpy` and `adb` into a calm, menu-bar-ready desktop companion for mirroring, controlling, and managing Android devices over USB, Wi-Fi, or Tailscale.

<!-- Screenshots
![Mirandro Control](docs/screenshot-control.png)
![Mirandro Apps](docs/screenshot-apps.png)
-->

## Key Features

- **USB & Wi-Fi First, Optional Tailscale Mode:** Connect immediately over USB or wireless ADB on your local network, with an optional Tailscale mode for remote access.
- **Menu Bar Hybrid Control:** Start/stop mirroring, take screenshots, and glance at live device status directly from the macOS menu bar or the main window.
- **Real-Time Telemetry:** Live FPS, network ping, battery level, charging state, and device temperature readouts.
- **Graceful Screen Recording:** Record device sessions cleanly with safe termination (`SIGTERM` before `SIGKILL`) so video files finalize properly.
- **One-Click Screenshots:** Capture full-resolution Android screenshots directly to your Mac.
- **Drag-and-Drop APK & File Push:** Drop `.apk` files to install them or any other file to push it straight to the device.
- **Virtual Display App Launcher:** Launch individual Android apps into their own virtual display window without waking or disturbing the main phone screen.
- **Camera Mirroring:** Stream your Android device's front or rear camera directly to your Mac via `scrcpy`.
- **Codec & Buffer Tuning:** Configurable H.265 (HEVC) encoding, bitrate, resolution, FPS caps, and video/audio buffering options.
- **Sleep/Wake Auto-Reconnect:** Automatically recovers dropped sessions after macOS sleep/wake or transient network interruptions while respecting intentional stops.

## Prerequisites

- **macOS 14.0 (Sonoma) or later** — builds as a macOS Universal Binary (Apple Silicon `arm64` & Intel `x86_64`).
- **Xcode Command Line Tools:**
  ```bash
  xcode-select --install
  ```
- **`scrcpy` and `adb` via Homebrew** (verified with `scrcpy 5.0.1+`):
  ```bash
  brew install scrcpy
  ```

## Build & Install

```bash
git clone https://github.com/<your-username>/mirandro.git
cd mirandro
./scripts/build_app.sh --install
```

This compiles `dist/Mirandro.app` as a Universal Binary, ad-hoc signs it, copies it to `/Applications/Mirandro.app`, and symlinks the optional `mirandro` CLI helper to `~/.local/bin/mirandro`.

For faster local iteration on your current Mac architecture only, you can run:

```bash
./scripts/build_app.sh --fast
```

## Important macOS Notes

### Unsigned / Ad-hoc Build (Gatekeeper)

Mirandro is ad-hoc signed and not notarized with an Apple Developer ID. **Building from source** with `./scripts/build_app.sh --install` is the recommended way to install it.

If you download a prebuilt unsigned copy and macOS Gatekeeper blocks it on first launch:
1. Open **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to the Mirandro notice; or
2. Clear the quarantine attribute from Terminal:
   ```bash
   xattr -cr /Applications/Mirandro.app
   ```

### Wi-Fi Mode (Local Network Permission)

On macOS 15 (Sequoia) and later, connecting to an Android device over Wi-Fi requires Local Network access. If you encounter `No route to host` when connecting over Wi-Fi, enable Mirandro under **System Settings > Privacy & Security > Local Network** and restart the app.

## Credits & Licensing

Mirandro is an independent third-party GUI and does **not** bundle `scrcpy` or `adb`. You install and update those tools separately on your machine.

- **Mirandro:** Licensed under the [MIT License](LICENSE).
- **scrcpy:** Created by Genymobile ([https://github.com/Genymobile/scrcpy](https://github.com/Genymobile/scrcpy)), licensed under the Apache License 2.0.
- **Ubuntu Font Family:** Bundled for UI typography under the Ubuntu Font Licence 1.0 — see [Resources/Fonts/UBUNTU-FONT-LICENCE.txt](Resources/Fonts/UBUNTU-FONT-LICENCE.txt).
