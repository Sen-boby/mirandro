<p align="center">
  <a href="./README.md">English</a> · <b>Bahasa Indonesia</b> · <a href="./README.ar.md">العربية</a>
</p>

# Mirandro

Mirandro v2.0 adalah antarmuka desktop lintas platform yang ringan untuk [`scrcpy`](https://github.com/Genymobile/scrcpy) dan `adb`, dibangun dengan **Tauri v2 (Rust)** serta **Svelte 5 + TypeScript + Tailwind CSS**. Dari satu basis kode terpadu untuk **Windows, Linux, dan macOS**, Mirandro menghadirkan tampilan desktop yang tenang dan rapi untuk mencerminkan layar (*mirroring*), mengontrol, merekam, serta mengelola perangkat Android melalui USB atau Wi-Fi.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./assets/mirandro-v2-night.png" />
    <source media="(prefers-color-scheme: light)" srcset="./assets/mirandro-v2-daylight.png" />
    <img src="./assets/mirandro-v2-daylight.png" alt="Antarmuka desktop Mirandro v2.0 menampilkan kontrol perangkat, preset kualitas, dan telemetri langsung" width="760" />
  </picture>
</p>

> **Mencari v1.0?** Kode sumber asli SwiftUI v1.0 khusus macOS diarsipkan di branch [`v1-macos-swift`](../../tree/v1-macos-swift).

## Fitur Utama

- **Mesin Bawaan Tanpa CLI (*Zero-CLI Bundled Engine*):** Paket rilis resmi sudah menyertakan biner `scrcpy` v5.1 dan `adb` yang tidak dimodifikasi — tidak perlu instalasi lewat CMD, PowerShell, atau Terminal.
- **Tema Ganda Daylight & Night:** Beralih dengan mudah antara tampilan **System**, **Daylight**, dan **Night** lewat pengalih tema di header atau melalui **Advanced -> Appearance**.
- **Penemuan ADB USB & Wi-Fi dengan Pra-Cek TCP (*Pre-Flight TCP Probe*):** Mendeteksi perangkat ADB USB dan nirkabel secara otomatis, mengisi alamat IP Wi-Fi ponsel secara otomatis, serta menjalankan pemeriksaan keterjangkauan TCP sebelum memulai sesi.
- **Preset Kualitas:** Beralih dengan mudah antara **Saver** (`960p · 2M · 30fps`), **Balanced** (`1080p · 3M · 60fps`), **Sharp** (`1600p · 6M · 60fps`), dan batas **Custom** (ukuran maksimum, bitrate video, serta FPS maksimum).
- **Kontrol Kecerahan Perangkat (*Device Brightness*):** Atur kecerahan layar ponsel langsung dari tab **Control** menggunakan penggeser `0%–100%`, input angka, dan tombol **Auto** (tersedia saat **Turn screen off** tidak aktif).
- **Telemetri Langsung:** Pemantauan waktu nyata untuk FPS, ping jaringan, tingkat baterai, status pengisian daya, dan suhu perangkat.
- **System Tray:** Menu baki sistem bawaan yang menampilkan status sesi secara langsung, dilengkapi pintasan tampilkan/sembunyikan jendela serta aksi Mulai/Hentikan Mirror.
- **Perekaman Layar yang Aman (`.mkv`):** Merekam sesi mirroring ke file `.mkv` dengan penghentian proses yang halus agar wadah video tersimpan sempurna tanpa rusak.
- **Peluncur Aplikasi *Virtual Display*:** Menjalankan aplikasi Android tertentu di jendela layar virtual tersendiri tanpa membangunkan atau mengganggu layar utama ponsel.
- **Seret & Lepas (*Drag-and-Drop*) APK dan Kirim File:** Seret file `.apk` ke aplikasi untuk menginstalnya otomatis via `adb`, atau seret file apa pun untuk langsung mengirimkannya ke `/sdcard/Download/`.
- **Tangkapan Layar Sekali Klik dengan Buka Folder:** Ambil tangkapan layar PNG resolusi penuh langsung ke komputer Anda dan buka lokasinya seketika di Finder, File Explorer, atau pengelola file Linux.
- **Mirroring Kamera dengan Orientasi & Flip:** Alirkan kamera depan atau belakang perangkat Android langsung ke desktop Anda melalui `scrcpy`, atur orientasi (`0°`, `90°`, `180°`, `270°`) serta **Flip** yang diterapkan secara langsung (*live apply*) di **Control**, dengan mikrofon ponsel dibisukan secara bawaan untuk mencegah umpan balik suara (*feedback*) speaker.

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
2. Klik **Refresh** di bilah atas (*top bar*), lalu pilih perangkat Anda dari daftar perangkat.
3. Pada tab **Control**, pilih preset kualitas: **Saver** (`960p · 2M · 30fps`), **Balanced** (`1080p · 3M · 60fps`), **Sharp** (`1600p · 6M · 60fps`), atau **Custom**.
4. Klik **Start Mirror** untuk membuka jendela mirroring secara langsung.

### Langkah 3 — Beralih ke Nirkabel (Wi-Fi ADB)

1. Pastikan ponsel dan komputer terhubung ke jaringan Wi-Fi yang sama saat ponsel masih tersambung lewat USB.
2. Buka tab **Advanced**, lalu klik **Enable TCP/IP** (atau **Detect IP**) — Mirandro akan mengaktifkan port `5555` dan mengisi alamat IP Wi-Fi ponsel Anda secara otomatis.
3. Cabut kabel USB, lalu klik **Probe** untuk mengecek keterjangkauan atau **Connect Wi-Fi** untuk langsung tersambung.
4. Pilih perangkat nirkabel tersebut di bilah atas, kemudian klik **Start Mirror**.

### Langkah 4 — Perekaman & Mirroring Kamera

- **Rekam Layar (`.mkv`):** Aktifkan tombol **Record (`.mkv`)** sebelum memulai sesi. Setelah selesai, klik **Stop** agar Mirandro menghentikan `scrcpy` secara halus sehingga file `.mkv` tersimpan rapi tanpa korup.
- **Mirroring Kamera, Orientasi & Flip (Android 12+):** Ubah **Video Source** ke **Front Camera** atau **Back Camera** sebelum mengklik **Start Mirror** untuk menampilkan umpan kamera ponsel langsung di desktop Anda. Gunakan pilihan orientasi (`0°`, `90°`, `180°`, `270°`) dan tombol **Flip** di tab **Control** — perubahan diterapkan secara langsung (*live apply*) saat sesi kamera berjalan. Audio mikrofon ponsel dibisukan secara bawaan untuk mencegah *feedback* speaker; jika Anda menggunakan headphone, aktifkan opsi **Camera Mic Audio**.

### Langkah 5 — Utilitas Harian

- **Kecerahan Perangkat (*Device Brightness*):** Pada tab **Control**, sesuaikan kecerahan layar ponsel menggunakan penggeser `0%–100%`, masukkan angka persentase secara langsung, atau aktifkan tombol **Auto** saat opsi **Turn screen off** dalam keadaan mati.
- **Tema Daylight & Night:** Ganti tema antara **System**, **Daylight**, dan **Night** kapan saja melalui pengalih tema di header atau di **Advanced -> Appearance**.
- **Tab Apps:** Klik **Refresh**, cari aplikasi yang terpasang, lalu klik aplikasi tersebut untuk menjalankannya di **Virtual Display** tersendiri tanpa mengganggu layar utama ponsel. *(Catatan keamanan: hindari meluncurkan atau mengutak-atik aplikasi VPN seperti `com.tailscale.ipn` saat berada dalam sesi jarak jauh yang aktif, karena gangguan pada VPN dapat memutus koneksi Anda.)*
- **Tab Files:** Seret dan lepas file `.apk` ke area drop untuk menginstalnya secara otomatis melalui `adb`, atau seret file lain apa pun untuk langsung mengirimkannya ke `/sdcard/Download/`.
- **Screenshot & Open Folder:** Klik **Screenshot** di **Top Bar**, tab **Control**, atau tab **Files** untuk menyimpan tangkapan layar `.png` beresolusi penuh, lalu klik **Open Folder** untuk langsung membuka lokasi file di Finder, File Explorer, atau pengelola file Linux.
- **System Tray:** Klik ikon Mirandro di baki sistem untuk memantau status sesi secara langsung, menampilkan atau menyembunyikan jendela utama, memulai/menghentikan mirroring, atau keluar dari aplikasi dengan bersih.

## Opsional: Cadangan System PATH & Pengguna Lanjutan

Sebagian besar pengguna tidak perlu menyentuh perintah CLI. Namun, Mirandro tetap mendukung biner yang terpasang di sistem untuk kebutuhan lanjutan:

- **Fallback Otomatis & Atomik:** Pada distro Linux dengan pustaka bersama (*shared libraries*) yang tidak kompatibel atau lingkungan terbatas saat biner bawaan tidak dapat berjalan, Mirandro otomatis beralih ke pasangan `scrcpy` dan `adb` di `System PATH` secara utuh (*atomic*).
- **Pilihan Sumber Mesin Manual (*Engine Source*):** Buka tab **Advanced** untuk mengganti **Engine Source** antara **`Auto (Bundled)`** dan **`System PATH`**, lalu klik **Recheck Engine** untuk memverifikasi ulang biner aktif. Mode `System PATH` sangat berguna bagi pengguna Android Studio atau Homebrew yang ingin berbagi server `adb` yang sama pada port `5037`.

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
