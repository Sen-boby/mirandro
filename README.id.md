<p align="center">
  <a href="./README.md">English</a> · <b>Bahasa Indonesia</b> · <a href="./README.ar.md">العربية</a>
</p>

# Mirandro

Mirandro v2.0 adalah antarmuka desktop lintas platform yang ringan untuk [`scrcpy`](https://github.com/Genymobile/scrcpy) dan `adb`, dibangun dengan **Tauri v2 (Rust)** serta **Svelte 5 + TypeScript + Tailwind CSS**. Dari satu basis kode terpadu untuk **Windows, Linux, dan macOS**, Mirandro menghadirkan tampilan desktop yang tenang dan rapi untuk mencerminkan layar (*mirroring*), mengontrol, merekam, serta mengelola perangkat Android melalui USB atau Wi-Fi.

<h2 align="center">Unduh Cepat (v2.0.0-beta.4)</h2>

<p align="center">
  <a href="https://github.com/Sen-boby/mirandro/releases/download/v2.0.0-beta.4/Mirandro_2.0.0-beta.4_x64-setup.exe"><img src="https://img.shields.io/badge/Windows%20x64-.exe-005FB8?style=for-the-badge" alt="Unduh Mirandro untuk Windows x64 (.exe)" /></a>
  <a href="https://github.com/Sen-boby/mirandro/releases/download/v2.0.0-beta.4/Mirandro_2.0.0-beta.4_universal.dmg"><img src="https://img.shields.io/badge/macOS%20Universal-.dmg-353942?style=for-the-badge" alt="Unduh Mirandro untuk macOS Universal (.dmg)" /></a>
  <a href="https://github.com/Sen-boby/mirandro/releases/download/v2.0.0-beta.4/Mirandro_2.0.0-beta.4_amd64.AppImage"><img src="https://img.shields.io/badge/Linux-.AppImage-805000?style=for-the-badge" alt="Unduh Mirandro untuk Linux (.AppImage)" /></a>
  <a href="https://github.com/Sen-boby/mirandro/releases/download/v2.0.0-beta.4/Mirandro_2.0.0-beta.4_amd64.deb"><img src="https://img.shields.io/badge/Linux-.deb-A80030?style=for-the-badge" alt="Unduh Mirandro untuk Linux (.deb)" /></a>
</p>

<p align="center">
  Windows SmartScreen: <em>Info selengkapnya → Tetap jalankan</em> · macOS: <em>Klik kanan Mirandro → Buka</em><br />
  <a href="https://github.com/Sen-boby/mirandro/releases">Versi sebelumnya dan catatan rilis lengkap</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./assets/mirandro-v2-night.png" />
    <source media="(prefers-color-scheme: light)" srcset="./assets/mirandro-v2-daylight.png" />
    <img src="./assets/mirandro-v2-daylight.png" alt="Tab Mirror Mirandro v2.0 saat ponsel belum terhubung, dengan panel View, Quality, Quick Toggles, dan Brightness" width="760" />
  </picture>
</p>

> **Mencari v1.0?** Kode sumber asli SwiftUI v1.0 khusus macOS diarsipkan di branch [`v1-macos-swift`](../../tree/v1-macos-swift).

## Fitur Utama

- **Mesin Bawaan Tanpa CLI (*Zero-CLI Bundled Engine*):** Paket rilis resmi sudah menyertakan biner `scrcpy` v5.1 dan `adb` yang tidak dimodifikasi — tidak perlu instalasi lewat CMD, PowerShell, atau Terminal.
- **Tema Day dan Night** dapat mengikuti tampilan sistem atau tetap menggunakan tema pilihan Anda.
- **Penemuan ADB USB & Wi-Fi dengan Pra-Cek TCP (*Pre-Flight TCP Probe*):** Mendeteksi perangkat ADB USB dan nirkabel secara otomatis, mengisi alamat IP Wi-Fi ponsel secara otomatis, serta menjalankan pemeriksaan keterjangkauan TCP sebelum memulai sesi.
- **Preset Kualitas:** Beralih dengan mudah antara **Saver** (`960p · 2M · 30fps`), **Balanced** (`1080p · 3M · 60fps`), **Sharp** (`1600p · 6M · 60fps`), dan batas **Custom** (ukuran maksimum, bitrate video, serta FPS maksimum).
- **Quick Toggles** di tab **Mirror** memudahkan Anda mengatur **Dim Screen**, **Stay Awake**, dan **Sound**.
- **Telemetri** di bilah atas menampilkan tingkat baterai, suhu, dan latensi jika tersedia.
- **System Tray:** Menu baki sistem bawaan yang menampilkan status sesi secara langsung, dilengkapi pintasan tampilkan/sembunyikan jendela serta aksi Mulai/Hentikan Mirror.
- **Perekaman Layar yang Aman (`.mkv`):** Merekam sesi mirroring ke file `.mkv` dengan penghentian proses yang halus agar wadah video tersimpan sempurna tanpa rusak.
- **Peluncur Aplikasi *Virtual Display*:** Menjalankan aplikasi Android tertentu di jendela layar virtual tersendiri tanpa membangunkan atau mengganggu layar utama ponsel.
- **Seret & Lepas (*Drag-and-Drop*) APK dan Kirim File:** Seret file `.apk` ke aplikasi untuk menginstalnya otomatis via `adb`, atau seret file apa pun untuk langsung mengirimkannya ke `/sdcard/Download/`.
- **Tangkapan layar** disimpan di komputer dalam format PNG beresolusi penuh. Klik **Show saved image** untuk melihat lokasi file.
- **Mirroring kamera** memungkinkan Anda menampilkan kamera depan atau belakang serta memutar dan membalik gambar selama sesi. Mikrofon dinonaktifkan secara bawaan.

## Instalasi (Tanpa CLI)

Mirandro sudah menyertakan **`scrcpy` v5.1** dan **`adb`** langsung di dalam setiap paket rilis resmi — Anda **tidak** perlu membuka CMD, PowerShell, atau Terminal untuk memasang dependensi:

- **Windows:** Unduh dan jalankan installer `.exe`.
- **macOS:** Unduh paket Universal `.dmg` (Apple Silicon & Intel) lalu seret **Mirandro** ke folder **Applications**.
- **Linux:** Unduh paket `.AppImage` atau `.deb` lalu jalankan Mirandro secara langsung.

Cukup instal, buka Mirandro, colokkan ponsel Android Anda, dan mulai mirroring.

## Cara Menggunakan

### Langkah 1 — Siapkan Perangkat Android Anda

1. Buka **Setelan > Tentang ponsel** (*Settings > About phone*) di perangkat Android, lalu ketuk **Nomor build** (*Build number*) sebanyak 7 kali untuk mengaktifkan **Opsi developer** (*Developer options*).
2. Masuk ke **Setelan > Sistem > Opsi developer** (atau **Setelan > Opsi developer**), lalu aktifkan **Debugging USB** (*USB debugging*).
3. Hubungkan ponsel ke komputer menggunakan kabel USB, lalu ketuk **Izinkan** (*Allow*) saat muncul dialog **"Izinkan debugging USB?"** di layar ponsel (Anda juga dapat mencentang *Selalu izinkan dari komputer ini*).

### Langkah 2 — Mirroring via USB

1. Hubungkan perangkat Android Anda ke komputer via USB dan buka Mirandro.
2. Klik **Refresh phones** di bilah atas, lalu pilih ponsel Anda.
3. Di tab **Mirror**, pilih **Phone Screen** pada panel **View**, lalu pilih **Saver**, **Balanced**, **Sharp**, atau **Custom** pada panel **Quality**.
4. Klik **Start Mirror** untuk membuka jendela mirroring secara langsung.

### Langkah 3 — Beralih ke Nirkabel (Wi-Fi ADB)

1. Pastikan ponsel dan komputer terhubung ke jaringan Wi-Fi yang sama saat ponsel masih tersambung lewat USB.
2. Buka **Settings → Wireless Setup**, lalu klik **Enable Wi-Fi**. Periksa **Phone IP** dan **Port** (bawaan `5555`). Jika alamat masih kosong, klik **Detect IP** atau masukkan secara manual.
3. Cabut kabel USB, lalu klik **Connect Wi-Fi**. Untuk menguji koneksi terlebih dahulu, buka **Engine & Diagnostics** dan klik **Test Wi-Fi**.
4. Pilih perangkat nirkabel tersebut di bilah atas, kemudian klik **Start Mirror**.

### Langkah 4 — Perekaman & Mirroring Kamera

- **Perekaman** — Setelah ponsel terhubung, aktifkan **Record** sebelum mengeklik **Start Mirror**. Klik **Stop Mirror** untuk menyelesaikan rekaman `.mkv`. Pilih lokasi penyimpanan di **Settings → Save Folder**.
- **Kamera (Android 12+)** — Di **Mirror → View**, pilih **Front Cam** atau **Back Cam**. Untuk menyertakan suara mikrofon, klik **Mic Off** sebelum memulai sesi. Gunakan **Rotate** dan **Flip** selama sesi berlangsung.

### Langkah 5 — Utilitas Harian

- **Kecerahan** — Di tab **Mirror**, nonaktifkan **Dim Screen** untuk mengatur kecerahan dengan penggeser **Brightness** atau pilih **Auto**.
- **Tampilan** — Gunakan bilah atas untuk beralih antara **Day** dan **Night**. Pilih **System** di **Settings → Appearance** agar tema mengikuti sistem.
- **Apps** — Cari aplikasi yang terpasang, lalu klik untuk membukanya di layar virtual terpisah. *(Catatan keamanan: hindari meluncurkan atau mengutak-atik aplikasi VPN seperti `com.tailscale.ipn` saat berada dalam sesi jarak jauh yang aktif, karena gangguan pada VPN dapat memutus koneksi Anda.)*
- **Files** — Seret dan lepas APK untuk memasangnya. File lain dikirim ke **Phone folder** (bawaan `/sdcard/Download/`).
- **Tangkapan layar** — Klik **Screenshot** di bilah bawah, lalu **Show saved image** untuk melihat lokasi file PNG.
- **System Tray:** Klik ikon Mirandro di baki sistem untuk memantau status sesi secara langsung, menampilkan atau menyembunyikan jendela utama, memulai/menghentikan mirroring, atau keluar dari aplikasi dengan bersih.

## Opsional: Cadangan System PATH & Pengguna Lanjutan

Sebagian besar pengguna tidak perlu menyentuh perintah CLI. Namun, Mirandro tetap mendukung biner yang terpasang di sistem untuk kebutuhan lanjutan:

- **Fallback Otomatis & Atomik:** Pada distro Linux dengan pustaka bersama (*shared libraries*) yang tidak kompatibel atau lingkungan terbatas saat biner bawaan tidak dapat berjalan, Mirandro otomatis beralih ke pasangan `scrcpy` dan `adb` di `System PATH` secara utuh (*atomic*).
- **Pilihan mesin** — Buka **Settings → Engine & Diagnostics**, pilih **Built-in Engine** atau **System PATH**, lalu klik **Recheck Engine** untuk memeriksa versi yang aktif. Mode `System PATH` sangat berguna bagi pengguna Android Studio atau Homebrew yang ingin berbagi server `adb` yang sama pada port `5037`.

Jika Anda memilih atau membutuhkan biner yang terpasang di sistem:

- **Windows:** `winget install Genymobile.scrcpy`
- **macOS:** `brew install scrcpy` *(menginstal `scrcpy` dan `adb` melalui `android-platform-tools`)*
- **Linux (Debian / Ubuntu):** `sudo apt install scrcpy adb`

## Catatan Platform

### Aplikasi macOS Belum Ditandatangani (Gatekeeper)

Rilis beta macOS prabangun saat ini belum ditandatangani (*unsigned*) dan belum dinotariskan dengan Apple Developer ID. Jika macOS Gatekeeper memblokir aplikasi saat pertama kali dibuka:

1. Hapus atribut karantina melalui Terminal:
   ```bash
   xattr -cr /Applications/Mirandro.app
   ```
2. Atau buka **System Settings > Privacy & Security**, gulir ke bawah, lalu klik **Open Anyway** di samping pemberitahuan Mirandro.

Pada macOS 15 (Sequoia) dan yang lebih baru, mirroring Wi-Fi dan Wi-Fi ADB juga memerlukan izin **Local Network** (**System Settings -> Privacy & Security -> Local Network**).

### Windows SmartScreen

Installer beta Windows prabangun saat ini belum ditandatangani. Jika Microsoft Defender SmartScreen menampilkan **"Windows protected your PC"**, klik **More info** lalu pilih **Run anyway**.

## Membangun dari Kode Sumber

### Kebutuhan Build

- **Node.js 20+** dan **npm**
- **Rust (stable)** melalui [rustup](https://rustup.rs/)
- **Perkakas build per platform:**
  - **macOS:** Xcode Command Line Tools (`xcode-select --install`)
  - **Windows:** Microsoft C++ Build Tools & WebView2 (sudah terpasang bawaan di Windows 10/11)
  - **Linux (Debian / Ubuntu):**
    ```bash
    sudo apt install libwebkit2gtk-4.1-dev build-essential curl wget file \
      libxdo-dev libssl-dev libayatana-appindicator3-dev librsvg2-dev patchelf
    ```

### Menjalankan & Memaketkan

```bash
git clone https://github.com/<your-username>/mirandro.git
cd mirandro
npm install
```

Jalankan dalam mode pengembangan (*development*):

```bash
npm run tauri dev
```

Bangun paket/installer produksi untuk sistem operasi Anda saat ini:

```bash
npm run tauri build
```

## Kredit & Lisensi

Mirandro adalah antarmuka pihak ketiga yang independen. Paket rilis prabangun menyertakan biner `scrcpy` v5.1 dan Android Platform-Tools (`adb`) yang tidak dimodifikasi beserta catatan atribusi `THIRD_PARTY_LICENSES.txt`.

- **Mirandro:** Berlisensi di bawah [MIT License](LICENSE).
- **scrcpy:** Dibuat oleh Genymobile ([https://github.com/Genymobile/scrcpy](https://github.com/Genymobile/scrcpy)), berlisensi di bawah Apache License 2.0.
- **Android Platform-Tools (`adb`):** Disediakan oleh Google ([https://developer.android.com/tools/releases/platform-tools](https://developer.android.com/tools/releases/platform-tools)), berlisensi di bawah Apache License 2.0.
- **Ubuntu Font Family:** Aset tipografi opsional di bawah Ubuntu Font Licence 1.0 — lihat [Resources/Fonts/UBUNTU-FONT-LICENCE.txt](Resources/Fonts/UBUNTU-FONT-LICENCE.txt).
