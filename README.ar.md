<p align="center">
  <a href="./README.md">English</a> · <a href="./README.id.md">Bahasa Indonesia</a> · <b>العربية</b>
</p>

<div dir="rtl">

# Mirandro

يُعَدّ Mirandro v2.0 واجهة سطح مكتب خفيفة ومتعددة المنصات لأداتي [`scrcpy`](https://github.com/Genymobile/scrcpy) و`adb`، مبنية باستخدام **Tauri v2 (Rust)** و**Svelte 5 + TypeScript + Tailwind CSS**. انطلاقاً من قاعدة شيفرة واحدة موحّدة لأنظمة **Windows وLinux وmacOS**، يوفّر التطبيق واجهة هادئة وأنيقة لعرض شاشة أجهزة Android والتحكم فيها وتسجيلها وإدارتها عبر USB أو Wi-Fi.

> **هل تبحث عن الإصدار v1.0؟** أُرشفت الشيفرة الأصلية للإصدار v1.0 المبني بـ SwiftUI لنظام macOS فقط في الفرع [`v1-macos-swift`](../../tree/v1-macos-swift).

## الميزات الرئيسية

- **اكتشاف أجهزة ADB عبر USB وWi-Fi مع فحص TCP مسبق:** يكتشف الأجهزة المتصلة عبر USB أو الشبكة اللاسلكية تلقائياً، ويدعم الاتصال السريع عبر Wi-Fi، كما يجري فحصاً سريعاً لإمكانية الوصول عبر TCP قبل بدء الجلسة.
- **إعدادات جودة جاهزة:** تنقّل بسلاسة بين **Saver** (`960p · 2M · 30fps`) و**Balanced** (`1080p · 3M · 60fps`) و**Sharp** (`1600p · 6M · 60fps`)، أو حدّد إعداداتك الخاصة عبر **Custom** (الحجم الأقصى، ومعدل البت للفيديو، والحد الأقصى للإطارات في الثانية).
- **بيانات قياس حيّة:** عرض فوري لمعدل الإطارات (FPS)، وزمن الاستجابة (Ping)، ومستوى البطارية، وحالة الشحن، ودرجة حرارة الجهاز.
- **أيقونة شريط النظام (System Tray):** قائمة مدمجة تعرض حالة الجلسة مباشرةً مع اختصارات سريعة لإظهار النافذة أو إخفائها وبدء البث أو إيقافه.
- **تسجيل شاشة آمن بصيغة (`.mkv`):** سجّل جلسات عرض الشاشة في ملفات `.mkv` مع إنهاء سليم للعملية حتى يُغلق ملف الفيديو بنجاح دون تلف.
- **مُشغِّل التطبيقات على شاشة افتراضية (Virtual Display):** افتح تطبيقات Android منفردةً في نوافذ عرض افتراضية مستقلة دون إيقاظ الشاشة الرئيسية للهاتف أو مقاطعتها.
- **السحب والإفلات لتثبيت APK ونقل الملفات:** اسحب ملفات `.apk` وأفلتها في التطبيق لتثبيتها تلقائياً عبر `adb`، أو أفلت أي ملف آخر لإرساله مباشرةً إلى `/sdcard/Download/`.
- **لقطات شاشة بنقرة واحدة مع فتح المجلد:** التقط صوراً عالية الدقة بصيغة PNG تُحفظ مباشرةً على حاسوبك، وانتقل فوراً إلى الملف المحفوظ في Finder أو File Explorer أو مدير الملفات في Linux.
- **عرض كاميرا الهاتف:** بثّ الكاميرا الأمامية أو الخلفية لجهاز Android مباشرةً إلى سطح المكتب عبر `scrcpy`.

## المتطلبات الأساسية (`scrcpy` و`adb`)

لا يُضمّن Mirandro أداتي `scrcpy` أو `adb` داخل حزمته — ثبّتهما بشكل منفصل وتأكّد من توفرهما في متغير البيئة `PATH`.

### macOS

</div>

<div dir="ltr">

```bash
brew install scrcpy
```

</div>

<div dir="rtl">

*(يثبّت Homebrew أداة `scrcpy` مع `adb` عبر حزمة `android-platform-tools`.)*

### Windows

</div>

<div dir="ltr">

```powershell
winget install Genymobile.scrcpy
```

</div>

<div dir="rtl">

يمكنك أيضاً التثبيت عبر [Scoop](https://scoop.sh/) باستخدام الأمر (`scoop install scrcpy`)، أو تنزيل حزمة [إصدار Windows الرسمي لـ scrcpy](https://github.com/Genymobile/scrcpy/releases) ثم إضافة مجلدها إلى `PATH` (تتضمن إصدارات Windows من `scrcpy` ملف `adb.exe`).

### Linux

**Debian / Ubuntu:**

</div>

<div dir="ltr">

```bash
sudo apt install scrcpy adb
```

</div>

<div dir="rtl">

**Arch Linux:**

</div>

<div dir="ltr">

```bash
sudo pacman -S scrcpy android-tools
```

</div>

<div dir="rtl">

**Fedora:**

</div>

<div dir="ltr">

```bash
sudo dnf install scrcpy android-tools
```

</div>

<div dir="rtl">

## دليل الاستخدام

### الخطوة 1 — تجهيز جهاز Android

1. افتح **الإعدادات > حول الهاتف** (**Settings > About phone**) على جهاز Android، وانقر على **رقم الإصدار** (**Build number**) 7 مرات لتفعيل **خيارات المطوّر** (**Developer options**).
2. انتقل إلى **الإعدادات > النظام > خيارات المطوّر** (أو **الإعدادات > خيارات المطوّر**) وفعّل **تصحيح أخطاء USB** (**USB debugging**).
3. وصّل الهاتف بالحاسوب عبر كابل USB، ثم انقر على **سماح** (**Allow**) في نافذة **"السماح بتصحيح أخطاء USB؟"** على شاشة الهاتف (يمكنك أيضاً تحديد خيار *السماح دائماً من هذا الكمبيوتر*).

### الخطوة 2 — عرض الشاشة عبر USB

1. وصّل جهاز Android بالحاسوب عبر كابل USB وشغّل Mirandro.
2. انقر على **Refresh** في الشريط العلوي، ثم اختر جهازك من قائمة الأجهزة.
3. من تبويب **Control**، اختر إعداد الجودة المناسب: **Saver** (`960p · 2M · 30fps`)، أو **Balanced** (`1080p · 3M · 60fps`)، أو **Sharp** (`1600p · 6M · 60fps`)، أو **Custom**.
4. انقر على **Start Mirror** لفتح نافذة العرض المباشر للشاشة.

### الخطوة 3 — التحويل إلى الاتصال اللاسلكي (Wi-Fi ADB)

1. تأكّد من اتصال الهاتف والحاسوب بشبكة Wi-Fi نفسها بينما لا يزال الهاتف متصلاً عبر USB.
2. افتح تبويب **Advanced** وانقر على **Enable TCP/IP** لتفعيل الاستماع على المنفذ `5555`.
3. افصل كابل USB، وأدخل عنوان IP الخاص بالهاتف (على المنفذ `5555`)، ثم انقر على **Probe** للتحقق من الاتصال أو **Connect Wi-Fi** للاتصال مباشرةً.
4. اختر الجهاز اللاسلكي من الشريط العلوي ثم انقر على **Start Mirror**.

### الخطوة 4 — تسجيل الشاشة وعرض الكاميرا

- **تسجيل الشاشة (`.mkv`):** فعّل خيار **Record (`.mkv`)** قبل بدء الجلسة. وعند الانتهاء، انقر على **Stop** حتى يرسل Mirandro إشارة إيقاف سليمة إلى `scrcpy` ويُحفظ ملف `.mkv` كاملاً دون تلف.
- **عرض الكاميرا (Android 12 فأحدث):** بدّل **Video Source** إلى **Front Camera** أو **Back Camera** قبل النقر على **Start Mirror** لبثّ الكاميرا مباشرةً إلى سطح المكتب.

### الخطوة 5 — الأدوات اليومية

- **تبويب Apps:** انقر على **Refresh**، وابحث عن التطبيق المثبّت، ثم انقر عليه لتشغيله داخل **Virtual Display** مستقل دون إيقاظ الشاشة الرئيسية للهاتف أو مقاطعتها. *(ملاحظة أمان: تجنّب تشغيل تطبيقات VPN أو التحكم بها — مثل `com.tailscale.ipn` — أثناء جلسة اتصال عن بُعد نشطة، لأن تعطّل الـ VPN قد يؤدي إلى قطع اتصالك.)*
- **تبويب Files:** اسحب ملفات `.apk` وأفلتها في منطقة الإفلات لتثبيتها تلقائياً عبر `adb`، أو أفلت أي ملف آخر لإرساله مباشرةً إلى `/sdcard/Download/`.
- **لقطات الشاشة وفتح المجلد:** انقر على **Screenshot** في **Top Bar** أو في تبويب **Control** أو **Files** لحفظ لقطة شاشة بدقة كاملة بصيغة `.png`، ثم انقر على **Open Folder** لعرض الملف المحفوظ مباشرةً في Finder أو File Explorer أو مدير الملفات في Linux.
- **أيقونة شريط النظام (System Tray):** استخدم أيقونة Mirandro في شريط النظام لمتابعة حالة الجلسة الحيّة، أو إظهار النافذة الرئيسية وإخفائها، أو بدء البث وإيقافه، أو إنهاء التطبيق بشكل سليم.

## البناء من الشيفرة المصدرية

### متطلبات البناء

- **Node.js 20+** و**npm**
- **Rust (stable)** عبر [rustup](https://rustup.rs/)
- **أدوات البناء الخاصة بكل نظام:**
  - **macOS:** أدوات سطر أوامر Xcode (`xcode-select --install`)
  - **Windows:** أدوات Microsoft C++ Build Tools وWebView2 (مثبّتة مسبقاً في Windows 10/11)
  - **Linux (Debian / Ubuntu):**

</div>

<div dir="ltr">

```bash
sudo apt install libwebkit2gtk-4.1-dev build-essential curl wget file \
  libxdo-dev libssl-dev libayatana-appindicator3-dev librsvg2-dev patchelf
```

</div>

<div dir="rtl">

### التشغيل وبناء الحزمة

</div>

<div dir="ltr">

```bash
git clone https://github.com/<your-username>/mirandro.git
cd mirandro
npm install
```

</div>

<div dir="rtl">

التشغيل في وضع التطوير:

</div>

<div dir="ltr">

```bash
npm run tauri dev
```

</div>

<div dir="rtl">

بناء حزمة أو مثبّت للإنتاج لنظام التشغيل الحالي:

</div>

<div dir="ltr">

```bash
npm run tauri build
```

</div>

<div dir="rtl">

## ملاحظات خاصة بالمنصات

### تطبيق macOS غير موقّع (Gatekeeper)

الإصدارات التجريبية الجاهزة لنظام macOS غير موقّعة حالياً ولم تخضع للتوثيق عبر Apple Developer ID. إذا منع macOS Gatekeeper تشغيل التطبيق عند أول فتح:

1. أزل سمة الحجر الصحي (quarantine) من خلال Terminal:

</div>

<div dir="ltr">

```bash
xattr -cr /Applications/Mirandro.app
```

</div>

<div dir="rtl">

2. أو افتح **System Settings > Privacy & Security**، ومرّر إلى الأسفل، ثم انقر على **Open Anyway** بجانب إشعار Mirandro.

على نظام macOS 15 (Sequoia) وما بعده، يتطلّب Wi-Fi ADB أيضاً منح إذن الشبكة المحلية (**System Settings > Privacy & Security > Local Network**).

## الحقوق والترخيص

تطبيق Mirandro واجهة مستقلة من طرف ثالث ولا يُضمّن أداتي `scrcpy` أو `adb`.

- **Mirandro:** مرخّص بموجب [رخصة MIT](LICENSE).
- **scrcpy:** من تطوير Genymobile ([https://github.com/Genymobile/scrcpy](https://github.com/Genymobile/scrcpy))، ومرخّص بموجب Apache License 2.0.
- **Ubuntu Font Family:** أصول خط اختيارية بموجب رخصة Ubuntu Font Licence 1.0 — راجع [Resources/Fonts/UBUNTU-FONT-LICENCE.txt](Resources/Fonts/UBUNTU-FONT-LICENCE.txt).

</div>
