<p align="center">
  <b>English</b> · <a href="./README.id.md">Bahasa Indonesia</a> · <a href="./README.ar.md">العربية</a>
</p>

# Mirandro

Mirandro v2.0 is a lightweight, cross-platform desktop GUI for [`scrcpy`](https://github.com/Genymobile/scrcpy) and `adb`, built with **Tauri v2 (Rust)** and **Svelte 5 + TypeScript + Tailwind CSS**. From a single unified codebase for **Windows, Linux, and macOS**, it provides a calm desktop interface for mirroring, controlling, recording, and managing Android devices over USB or Wi-Fi.

<h2 align="center">Quick Download (v2.0.0-beta.4)</h2>

<p align="center">
  <a href="https://github.com/Sen-boby/mirandro/releases/download/v2.0.0-beta.4/Mirandro_2.0.0-beta.4_x64-setup.exe"><img src="https://img.shields.io/badge/Windows%20x64-.exe-005FB8?style=for-the-badge" alt="Download Mirandro for Windows x64 (.exe)" /></a>
  <a href="https://github.com/Sen-boby/mirandro/releases/download/v2.0.0-beta.4/Mirandro_2.0.0-beta.4_universal.dmg"><img src="https://img.shields.io/badge/macOS%20Universal-.dmg-353942?style=for-the-badge" alt="Download Mirandro for macOS Universal (.dmg)" /></a>
  <a href="https://github.com/Sen-boby/mirandro/releases/download/v2.0.0-beta.4/Mirandro_2.0.0-beta.4_amd64.AppImage"><img src="https://img.shields.io/badge/Linux-.AppImage-805000?style=for-the-badge" alt="Download Mirandro for Linux (.AppImage)" /></a>
  <a href="https://github.com/Sen-boby/mirandro/releases/download/v2.0.0-beta.4/Mirandro_2.0.0-beta.4_amd64.deb"><img src="https://img.shields.io/badge/Linux-.deb-A80030?style=for-the-badge" alt="Download Mirandro for Linux (.deb)" /></a>
</p>

<p align="center">
  Windows SmartScreen: <em>More info → Run anyway</em> · macOS: <em>Right-click Mirandro → Open</em><br />
  <a href="https://github.com/Sen-boby/mirandro/releases">Older versions and full release notes</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./assets/mirandro-v2-night.png" />
    <source media="(prefers-color-scheme: light)" srcset="./assets/mirandro-v2-daylight.png" />
    <img src="./assets/mirandro-v2-daylight.png" alt="Mirandro v2.0 Mirror tab with no phone connected, showing View, Quality, Quick Toggles and Brightness" width="760" />
  </picture>
</p>

> **Looking for v1.0?** The original macOS-only SwiftUI v1.0 codebase is archived on the [`v1-macos-swift`](../../tree/v1-macos-swift) branch.

## Key Features

- **Zero-CLI Bundled Engine:** Prebuilt installers include unmodified `scrcpy` v5.1 and `adb` binaries out of the box — no CMD, PowerShell, or Terminal setup required.
- **Day and Night themes** follow your system appearance or stay on your preferred theme.
- **USB & Wi-Fi ADB Discovery with Pre-Flight TCP Probe:** Automatically discovers USB and wireless ADB targets, auto-detects your phone's Wi-Fi IP, and runs a fast TCP reachability check before starting a session.
- **Quality Presets:** Switch cleanly between **Saver** (`960p · 2M · 30fps`), **Balanced** (`1080p · 3M · 60fps`), **Sharp** (`1600p · 6M · 60fps`), and **Custom** limits (max size, video bitrate, and max FPS).
- **Quick Toggles** on the **Mirror** tab control **Dim Screen**, **Stay Awake** and **Sound**.
- **Live telemetry** in the top bar shows battery level, temperature and latency when available.
- **System Tray:** Native tray menu showing live session status with quick window toggle and Start/Stop Mirror actions.
- **Graceful Screen Recording (`.mkv`):** Record mirroring sessions to `.mkv` files with graceful process termination so video containers finalize cleanly without corruption.
- **Virtual Display App Launcher:** Launch individual Android apps into dedicated virtual display windows without waking or interrupting the main device screen.
- **Drag-and-Drop APK & File Push:** Drop `.apk` files onto the app to install them via `adb`, or drop any other file to push it straight to `/sdcard/Download/`.
- **Screenshots** save full-resolution PNGs to your computer. Use **Show saved image** to find the file.
- **Camera mirroring** lets you stream either camera, rotate the image or flip it while mirroring. The microphone starts muted.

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
2. Click **Refresh phones** in the top bar and select your phone.
3. On **Mirror**, select **Phone Screen** under **View**, then choose **Saver**, **Balanced**, **Sharp** or **Custom** under **Quality**.
4. Click **Start Mirror** to launch the live mirroring window.

### Step 3 — Switch to Wireless (Wi-Fi ADB)

1. Connect your phone and computer to the same Wi-Fi network while the phone is still plugged in over USB.
2. Open **Settings → Wireless Setup** and click **Enable Wi-Fi**. Check **Phone IP** and **Port** (default `5555`). If the address is blank, click **Detect IP** or enter it manually.
3. Unplug the USB cable and click **Connect Wi-Fi**. To check reachability first, expand **Engine & Diagnostics** and click **Test Wi-Fi**.
4. Select the wireless device from the top bar and click **Start Mirror**.

### Step 4 — Recording & Camera Mirroring

- **Recording** — With a phone connected, turn on **Record** before clicking **Start Mirror**. Click **Stop Mirror** to finish the `.mkv` file. Choose where to save recordings under **Settings → Save Folder**.
- **Camera (Android 12+)** — Under **Mirror → View**, select **Front Cam** or **Back Cam**. To include microphone audio, click **Mic Off** before starting. Use **Rotate** and **Flip** during the session.

### Step 5 — Daily Utilities

- **Brightness** — On **Mirror**, turn off **Dim Screen** to adjust the brightness slider or select **Auto**.
- **Appearance** — Use the top bar to switch between **Day** and **Night**. Choose **System** in **Settings → Appearance** to follow your desktop theme.
- **Apps** — Search for an installed app and select it to launch it on a separate virtual display. *(Safety note: do not launch or manipulate VPN apps such as `com.tailscale.ipn` over an active remote session, as disrupting the VPN can drop your connection.)*
- **Files** — Drop an APK to install it or other files to send them to **Phone folder** (default `/sdcard/Download/`).
- **Screenshots** — Click **Screenshot** in the bottom bar, then **Show saved image** to locate the PNG.
- **System Tray:** Click the Mirandro tray icon to check live session status, show or hide the main window, start or stop mirroring, or quit cleanly.

## Optional: System PATH Fallback & Power Users

Most users never need to touch CLI tools. However, Mirandro also supports system-installed binaries for advanced workflows:

- **Automatic Atomic Fallback:** On Linux distributions with incompatible shared libraries or in restricted environments where the bundled binaries cannot run, Mirandro automatically falls back to `scrcpy` and `adb` on your `System PATH` as a single atomic pair.
- **Engine selection** — Open **Settings → Engine & Diagnostics**, choose **Built-in Engine** or **System PATH**, then click **Recheck Engine** to verify the active versions. Switching to `System PATH` is especially useful for Android Studio or Homebrew users who want Mirandro to share the same `adb` server on port `5037`.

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
