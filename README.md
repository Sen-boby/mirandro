<p align="center">
  <b>English</b> · <a href="./README.id.md">Bahasa Indonesia</a> · <a href="./README.ar.md">العربية</a>
</p>

# Mirandro

Mirandro v2.0 is a lightweight, cross-platform desktop GUI for [`scrcpy`](https://github.com/Genymobile/scrcpy) and `adb`, built with **Tauri v2 (Rust)** and **Svelte 5 + TypeScript + Tailwind CSS**. From a single unified codebase for **Windows, Linux, and macOS**, it provides a calm desktop interface for mirroring, controlling, recording, and managing Android devices over USB or Wi-Fi.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./assets/mirandro-v2-night.png" />
    <source media="(prefers-color-scheme: light)" srcset="./assets/mirandro-v2-daylight.png" />
    <img src="./assets/mirandro-v2-daylight.png" alt="Mirandro v2.0 desktop interface showing device controls, quality presets, and live telemetry" width="760" />
  </picture>
</p>

> **Looking for v1.0?** The original macOS-only SwiftUI v1.0 codebase is archived on the [`v1-macos-swift`](../../tree/v1-macos-swift) branch.

## Key Features

- **Zero-CLI Bundled Engine:** Prebuilt installers include unmodified `scrcpy` v5.1 and `adb` binaries out of the box — no CMD, PowerShell, or Terminal setup required.
- **Daylight & Night Dual Theme:** Switch effortlessly between **System**, **Daylight**, and **Night** appearances from the header switcher or **Advanced -> Appearance**.
- **USB & Wi-Fi ADB Discovery with Pre-Flight TCP Probe:** Automatically discovers USB and wireless ADB targets, auto-detects your phone's Wi-Fi IP, and runs a fast TCP reachability check before starting a session.
- **Quality Presets:** Switch cleanly between **Saver** (`960p · 2M · 30fps`), **Balanced** (`1080p · 3M · 60fps`), **Sharp** (`1600p · 6M · 60fps`), and **Custom** limits (max size, video bitrate, and max FPS).
- **Device Brightness Control:** Adjust your phone's screen brightness directly from the **Control** tab with a `0%–100%` slider, numeric input, and **Auto** toggle (available when **Turn screen off** is off).
- **Live Telemetry:** Real-time readouts for FPS, network ping, battery level, charging state, and device temperature.
- **System Tray:** Native tray menu showing live session status with quick window toggle and Start/Stop Mirror actions.
- **Graceful Screen Recording (`.mkv`):** Record mirroring sessions to `.mkv` files with graceful process termination so video containers finalize cleanly without corruption.
- **Virtual Display App Launcher:** Launch individual Android apps into dedicated virtual display windows without waking or interrupting the main device screen.
- **Drag-and-Drop APK & File Push:** Drop `.apk` files onto the app to install them via `adb`, or drop any other file to push it straight to `/sdcard/Download/`.
- **One-Click Screenshots with Open Folder Reveal:** Capture full-resolution PNG screenshots directly to your computer and jump straight to the saved file in Finder, File Explorer, or your Linux file manager.
- **Camera Mirroring with Orientation & Flip:** Stream your Android device's front or rear camera directly to your desktop via `scrcpy`, adjust orientation (`0°`, `90°`, `180°`, `270°`) and **Flip** with live apply in **Control**, with microphone audio muted by default to prevent speaker feedback.

## Installation (Zero-CLI Setup)

Mirandro bundles **`scrcpy` v5.1** and **`adb`** directly inside every official release package — you do **not** need to open CMD, PowerShell, or Terminal to install dependencies:

- **Windows:** Download and run the `.exe` installer.
- **macOS:** Download the Universal `.dmg` (Apple Silicon & Intel) and drag **Mirandro** into **Applications**.
- **Linux:** Download the `.AppImage` or `.deb` package and launch Mirandro directly.

Just install, open Mirandro, plug in your Android phone, and start mirroring.

## How to Use

### Step 1 — Prepare Your Android Device

1. Open **Settings > About phone** on your Android device and tap **Build number** 7 times to enable **Developer options**.
2. Go to **Settings > System > Developer options** (or **Settings > Developer options**) and turn on **USB debugging**.
3. Connect your phone to your computer via USB and tap **Allow** on the **"Allow USB debugging?"** prompt on your phone (you can also check *Always allow from this computer*).

### Step 2 — Mirror via USB

1. Plug your Android device into your computer via USB and launch Mirandro.
2. Click **Refresh** in the top bar and select your device from the device list.
3. On the **Control** tab, choose a quality preset: **Saver** (`960p · 2M · 30fps`), **Balanced** (`1080p · 3M · 60fps`), **Sharp** (`1600p · 6M · 60fps`), or **Custom**.
4. Click **Start Mirror** to launch the live mirroring window.

### Step 3 — Switch to Wireless (Wi-Fi ADB)

1. Connect your phone and computer to the same Wi-Fi network while the phone is still plugged in over USB.
2. Open the **Advanced** tab and click **Enable TCP/IP** (or **Detect IP**) — Mirandro enables port `5555` and automatically fills in your phone's Wi-Fi IP address.
3. Unplug the USB cable, then click **Probe** to verify reachability or **Connect Wi-Fi** to connect.
4. Select the wireless device from the top bar and click **Start Mirror**.

### Step 4 — Recording & Camera Mirroring

- **Screen Recording (`.mkv`):** Toggle **Record (`.mkv`)** on before starting a session. When you are done, click **Stop** so Mirandro signals `scrcpy` gracefully and finalizes the `.mkv` file without corruption.
- **Camera Mirroring, Orientation & Flip (Android 12+):** Switch **Video Source** to **Front Camera** or **Back Camera** before clicking **Start Mirror** to stream your phone's camera feed to your desktop. Use the **Orientation** buttons (`0°`, `90°`, `180°`, `270°`) and **Flip** toggle in **Control** — changes apply live during an active camera session. Phone microphone audio is muted by default to prevent speaker feedback; if you are wearing headphones, enable the opt-in **Camera Mic Audio** toggle.

### Step 5 — Daily Utilities

- **Device Brightness:** In the **Control** tab, adjust your phone's screen brightness using the `0%–100%` slider, enter an exact value in the numeric input, or toggle **Auto** brightness whenever **Turn screen off** is off.
- **Daylight & Night Theme:** Switch between **System**, **Daylight**, and **Night** themes anytime from the header theme switcher or **Advanced -> Appearance**.
- **Apps tab:** Click **Refresh**, search for an installed app, and click it to launch it in its own **Virtual Display** without waking or disturbing the main phone screen. *(Safety note: do not launch or manipulate VPN apps such as `com.tailscale.ipn` over an active remote session, as disrupting the VPN can drop your connection.)*
- **Files tab:** Drag and drop `.apk` files onto the drop zone to auto-install them via `adb`, or drop any other file to push it straight to `/sdcard/Download/`.
- **Screenshots & Open Folder:** Click **Screenshot** in the **Top Bar**, **Control** tab, or **Files** tab to capture a full-resolution `.png`, then click **Open Folder** to reveal the saved file in Finder, File Explorer, or your Linux file manager.
- **System Tray:** Click the Mirandro tray icon to check live session status, show or hide the main window, start or stop mirroring, or quit cleanly.

## Optional: System PATH Fallback & Power Users

Most users never need to touch CLI tools. However, Mirandro also supports system-installed binaries for advanced workflows:

- **Automatic Atomic Fallback:** On Linux distributions with incompatible shared libraries or in restricted environments where the bundled binaries cannot run, Mirandro automatically falls back to `scrcpy` and `adb` on your `System PATH` as a single atomic pair.
- **Manual Engine Source Override:** Open the **Advanced** tab to switch **Engine Source** between **`Auto (Bundled)`** and **`System PATH`**, and click **Recheck Engine** to re-verify active binaries. Switching to `System PATH` is especially useful for Android Studio or Homebrew users who want Mirandro to share the same `adb` server on port `5037`.

If you prefer or need system-installed binaries:

- **Windows:** `winget install Genymobile.scrcpy`
- **macOS:** `brew install scrcpy` *(installs `scrcpy` and `adb` via `android-platform-tools`)*
- **Linux (Debian / Ubuntu):** `sudo apt install scrcpy adb`

## Platform Notes

### macOS Unsigned App (Gatekeeper)

Prebuilt macOS beta releases are currently unsigned and not notarized with an Apple Developer ID. If macOS Gatekeeper blocks the app on first launch:

1. Clear the quarantine attribute from Terminal:
   ```bash
   xattr -cr /Applications/Mirandro.app
   ```
2. Or open **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to the Mirandro notice.

On macOS 15 (Sequoia) and later, Wi-Fi mirroring and Wi-Fi ADB also require **Local Network** permission (**System Settings -> Privacy & Security -> Local Network**).

### Windows SmartScreen

Prebuilt Windows beta installers are currently unsigned. If Microsoft Defender SmartScreen displays **"Windows protected your PC"**, click **More info** and then **Run anyway**.

## Build from Source

### Build Requirements

- **Node.js 20+** and **npm**
- **Rust (stable)** via [rustup](https://rustup.rs/)
- **Platform build tools:**
  - **macOS:** Xcode Command Line Tools (`xcode-select --install`)
  - **Windows:** Microsoft C++ Build Tools & WebView2 (pre-installed on Windows 10/11)
  - **Linux (Debian / Ubuntu):**
    ```bash
    sudo apt install libwebkit2gtk-4.1-dev build-essential curl wget file \
      libxdo-dev libssl-dev libayatana-appindicator3-dev librsvg2-dev patchelf
    ```

### Run & Bundle

```bash
git clone https://github.com/<your-username>/mirandro.git
cd mirandro
npm install
```

Start in development mode:

```bash
npm run tauri dev
```

Build a production installer/bundle for your current OS:

```bash
npm run tauri build
```

## Credits & Licensing

Mirandro is an independent third-party GUI. Prebuilt release packages bundle unmodified `scrcpy` v5.1 and Android Platform-Tools (`adb`) binaries alongside a `THIRD_PARTY_LICENSES.txt` attribution notice.

- **Mirandro:** Licensed under the [MIT License](LICENSE).
- **scrcpy:** Created by Genymobile ([https://github.com/Genymobile/scrcpy](https://github.com/Genymobile/scrcpy)), licensed under the Apache License 2.0.
- **Android Platform-Tools (`adb`):** Provided by Google ([https://developer.android.com/tools/releases/platform-tools](https://developer.android.com/tools/releases/platform-tools)), licensed under the Apache License 2.0.
- **Ubuntu Font Family:** Optional typography assets under the Ubuntu Font Licence 1.0 — see [Resources/Fonts/UBUNTU-FONT-LICENCE.txt](Resources/Fonts/UBUNTU-FONT-LICENCE.txt).
