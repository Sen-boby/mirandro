<p align="center">
  <a href="./README.md">English</a> · <a href="./README.id.md">Bahasa Indonesia</a> · <b>العربية</b>
</p>

<div dir="rtl">

# Mirandro

يُعَدّ Mirandro v2.0 واجهة سطح مكتب خفيفة ومتعددة المنصات لأداتي [`scrcpy`](https://github.com/Genymobile/scrcpy) و`adb`، مبنية باستخدام **Tauri v2 (Rust)** و**Svelte 5 + TypeScript + Tailwind CSS**. انطلاقاً من قاعدة شيفرة واحدة موحّدة لأنظمة **Windows وLinux وmacOS**، يوفّر التطبيق واجهة هادئة وأنيقة لعرض شاشة أجهزة Android والتحكم فيها وتسجيلها وإدارتها عبر USB أو Wi-Fi.

</div>

<h2 align="center" dir="rtl">تنزيل سريع <span dir="ltr">(v2.0.0-beta.4)</span></h2>

<p align="center" dir="ltr">
  <a href="https://github.com/Sen-boby/mirandro/releases/download/v2.0.0-beta.4/Mirandro_2.0.0-beta.4_x64-setup.exe"><img src="https://img.shields.io/badge/Windows%20x64-.exe-005FB8?style=for-the-badge" alt="تنزيل Mirandro لنظام Windows x64 (.exe)" /></a>
  <a href="https://github.com/Sen-boby/mirandro/releases/download/v2.0.0-beta.4/Mirandro_2.0.0-beta.4_universal.dmg"><img src="https://img.shields.io/badge/macOS%20Universal-.dmg-353942?style=for-the-badge" alt="تنزيل Mirandro لنظام macOS Universal (.dmg)" /></a>
  <a href="https://github.com/Sen-boby/mirandro/releases/download/v2.0.0-beta.4/Mirandro_2.0.0-beta.4_amd64.AppImage"><img src="https://img.shields.io/badge/Linux-.AppImage-805000?style=for-the-badge" alt="تنزيل Mirandro لنظام Linux (.AppImage)" /></a>
  <a href="https://github.com/Sen-boby/mirandro/releases/download/v2.0.0-beta.4/Mirandro_2.0.0-beta.4_amd64.deb"><img src="https://img.shields.io/badge/Linux-.deb-A80030?style=for-the-badge" alt="تنزيل Mirandro لنظام Linux (.deb)" /></a>
</p>

<p align="center" dir="rtl">
  <span dir="ltr">Windows SmartScreen</span>: <em>مزيد من المعلومات ← تشغيل على أي حال</em> · <span dir="ltr">macOS</span>: <em>انقر بزر الماوس الأيمن على Mirandro ← فتح</em><br />
  <a href="https://github.com/Sen-boby/mirandro/releases">الإصدارات السابقة وملاحظات الإصدار الكاملة</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./assets/mirandro-v2-night.png" />
    <source media="(prefers-color-scheme: light)" srcset="./assets/mirandro-v2-daylight.png" />
    <img src="./assets/mirandro-v2-daylight.png" alt="تبويب Mirror في Mirandro v2.0 قبل توصيل الهاتف، ويعرض خيارات العرض والجودة والإعدادات السريعة والسطوع" width="760" />
  </picture>
</p>

<div dir="rtl">

> **هل تبحث عن الإصدار v1.0؟** أُرشفت الشيفرة الأصلية للإصدار v1.0 المبني بـ SwiftUI لنظام macOS فقط في الفرع [`v1-macos-swift`](../../tree/v1-macos-swift).

## الميزات الرئيسية

- **محرّك مدمج بدون سطر أوامر (Zero-CLI):** تتضمن حزم التثبيت الرسمية نسختين غير معدّلتين من `scrcpy` v5.1 و`adb` جاهزتين فوراً دون الحاجة إلى إعداد عبر CMD أو PowerShell أو Terminal.
- **المظهر النهاري والليلي** — اختر **Day** أو **Night** أو اتبع مظهر النظام تلقائياً.
- **اكتشاف أجهزة ADB عبر USB وWi-Fi مع فحص TCP مسبق:** يكتشف الأجهزة المتصلة عبر USB أو الشبكة اللاسلكية تلقائياً، ويجلب عنوان IP الخاص بهاتفك تلقائياً، كما يجري فحصاً سريعاً لإمكانية الوصول عبر TCP قبل بدء الجلسة.
- **إعدادات جودة جاهزة:** تنقّل بسلاسة بين **Saver** (`960p · 2M · 30fps`) و**Balanced** (`1080p · 3M · 60fps`) و**Sharp** (`1600p · 6M · 60fps`)، أو حدّد إعداداتك الخاصة عبر **Custom** (الحجم الأقصى، ومعدل البت للفيديو، والحد الأقصى للإطارات في الثانية).
- **الإعدادات السريعة** — تتيح لك لوحة **Quick Toggles** في تبويب **Mirror** التحكم في **Dim Screen** و**Stay Awake** و**Sound**.
- **بيانات الهاتف** — يعرض الشريط العلوي مستوى البطارية ودرجة الحرارة وزمن الاستجابة عند توفرها.
- **أيقونة شريط النظام (System Tray):** قائمة مدمجة تعرض حالة الجلسة مباشرةً مع اختصارات سريعة لإظهار النافذة أو إخفائها وبدء البث أو إيقافه.
- **تسجيل شاشة آمن بصيغة (`.mkv`):** سجّل جلسات عرض الشاشة في ملفات `.mkv` مع إنهاء سليم للعملية حتى يُغلق ملف الفيديو بنجاح دون تلف.
- **مُشغِّل التطبيقات على شاشة افتراضية (Virtual Display):** افتح تطبيقات Android منفردةً في نوافذ عرض افتراضية مستقلة دون إيقاظ الشاشة الرئيسية للهاتف أو مقاطعتها.
- **السحب والإفلات لتثبيت APK ونقل الملفات:** اسحب ملفات `.apk` وأفلتها في التطبيق لتثبيتها تلقائياً عبر `adb`، أو أفلت أي ملف آخر لإرساله مباشرةً إلى `/sdcard/Download/`.
- **لقطات الشاشة** — احفظ الصورة بدقة كاملة بصيغة PNG على حاسوبك، ثم انقر على **Show saved image** لعرض موقع الملف.
- **عرض الكاميرا** — يمكنك بثّ صورة الكاميرا الأمامية أو الخلفية وتدويرها أو عكسها أثناء العرض. يكون الميكروفون مكتوماً افتراضياً.

## التثبيت (بدون سطر أوامر)

يُضمّن Mirandro أداتي **`scrcpy` v5.1** و**`adb`** مباشرةً داخل كل حزمة إصدار رسمية — لن تحتاج إلى فتح CMD أو PowerShell أو Terminal لتثبيت أي متطلبات:

- **Windows:** نزّل مثبّت `.exe` وشغّله مباشرةً.
- **macOS:** نزّل حزمة Universal `.dmg` (لمعالجات Apple Silicon وIntel) واسحب **Mirandro** إلى مجلد **Applications**.
- **Linux:** نزّل حزمة `.AppImage` أو `.deb` وشغّل Mirandro مباشرةً.

ما عليك سوى التثبيت وفتح Mirandro وتوصيل هاتف Android لبدء عرض الشاشة فوراً.

## دليل الاستخدام

### الخطوة 1 — تجهيز جهاز Android

1. افتح **الإعدادات > حول الهاتف** (**Settings > About phone**) على جهاز Android، وانقر على **رقم الإصدار** (**Build number**) 7 مرات لتفعيل **خيارات المطوّر** (**Developer options**).
2. انتقل إلى **الإعدادات > النظام > خيارات المطوّر** (أو **الإعدادات > خيارات المطوّر**) وفعّل **تصحيح أخطاء USB** (**USB debugging**).
3. وصّل الهاتف بالحاسوب عبر كابل USB، ثم انقر على **سماح** (**Allow**) في نافذة **"السماح بتصحيح أخطاء USB؟"** على شاشة الهاتف (يمكنك أيضاً تحديد خيار *السماح دائماً من هذا الكمبيوتر*).

### الخطوة 2 — عرض الشاشة عبر USB

1. وصّل جهاز Android بالحاسوب عبر كابل USB وشغّل Mirandro.
2. انقر على **Refresh phones** في الشريط العلوي، ثم اختر هاتفك.
3. في تبويب **Mirror**، اختر **Phone Screen** من لوحة **View**، ثم اختر **Saver** أو **Balanced** أو **Sharp** أو **Custom** من لوحة **Quality**.
4. انقر على **Start Mirror** لفتح نافذة العرض المباشر للشاشة.

### الخطوة 3 — التحويل إلى الاتصال اللاسلكي (Wi-Fi ADB)

1. تأكّد من اتصال الهاتف والحاسوب بشبكة Wi-Fi نفسها بينما لا يزال الهاتف متصلاً عبر USB.
2. افتح <strong dir="ltr">Settings → Wireless Setup</strong> وانقر على **Enable Wi-Fi**. تحقّق من عنوان الهاتف في **Phone IP** ورقم المنفذ في **Port** (القيمة الافتراضية `5555`). إذا كان حقل العنوان فارغاً، فانقر على **Detect IP** أو أدخله يدوياً.
3. افصل كابل USB وانقر على **Connect Wi-Fi**. لاختبار الاتصال أولاً، وسّع قسم **Engine & Diagnostics** وانقر على **Test Wi-Fi**.
4. اختر الجهاز اللاسلكي من الشريط العلوي ثم انقر على **Start Mirror**.

### الخطوة 4 — تسجيل الشاشة وعرض الكاميرا

- **التسجيل** — بعد توصيل الهاتف، فعّل **Record** قبل النقر على **Start Mirror**. انقر على **Stop Mirror** لإنهاء التسجيل وحفظ ملف `.mkv`. يمكنك اختيار مجلد الحفظ من <strong dir="ltr">Settings → Save Folder</strong>.
- **الكاميرا (Android 12 فأحدث)** — افتح <strong dir="ltr">Mirror → View</strong> واختر **Front Cam** أو **Back Cam**. لتشغيل الميكروفون، انقر على **Mic Off** قبل بدء الجلسة. استخدم **Rotate** و**Flip** أثناء العرض.

### الخطوة 5 — الأدوات اليومية

- **السطوع** — في تبويب **Mirror**، عطّل **Dim Screen** لضبط السطوع باستخدام شريط **Brightness** أو اختر **Auto**.
- **المظهر** — بدّل بين **Day** و**Night** من الشريط العلوي. لمطابقة مظهر النظام، اختر **System** من <strong dir="ltr">Settings → Appearance</strong>.
- **التطبيقات** — في تبويب **Apps**، ابحث عن تطبيق مثبّت وانقر عليه لتشغيله على شاشة افتراضية مستقلة. *(ملاحظة أمان: تجنّب تشغيل تطبيقات VPN أو التحكم بها — مثل `com.tailscale.ipn` — أثناء جلسة اتصال عن بُعد نشطة، لأن تعطّل الـ VPN قد يؤدي إلى قطع اتصالك.)*
- **الملفات** — أفلت ملف APK في تبويب **Files** لتثبيته. تُرسل الملفات الأخرى إلى المجلد المحدد في **Phone folder** (المسار الافتراضي <span dir="ltr"><code>/sdcard/Download/</code></span>).
- **لقطات الشاشة** — انقر على **Screenshot** في الشريط السفلي، ثم على **Show saved image** لعرض موقع ملف PNG.
- **أيقونة شريط النظام (System Tray):** استخدم أيقونة Mirandro في شريط النظام لمتابعة حالة الجلسة الحيّة، أو إظهار النافذة الرئيسية وإخفائها، أو بدء البث وإيقافه، أو إنهاء التطبيق بشكل سليم.

## اختياري: الرجوع إلى System PATH وللمستخدمين المتقدمين

لن يحتاج معظم المستخدمين إلى التعامل مع أدوات سطر الأوامر إطلاقاً. ومع ذلك، يدعم Mirandro استخدام الملفات التنفيذية المثبّتة على النظام لسيناريوهات الاستخدام المتقدمة:

- **الرجوع التلقائي المتكامل (Atomic Fallback):** في توزيعات Linux التي تختلف فيها المكتبات المشتركة أو في البيئات المقيّدة التي يتعذّر فيها تشغيل الملفات المدمجة، ينتقل Mirandro تلقائياً إلى استخدام `scrcpy` و`adb` من `System PATH` كزوج متكامل واحد.
- **اختيار المحرّك** — افتح <strong dir="ltr">Settings → Engine & Diagnostics</strong>، واختر **Built-in Engine** أو **System PATH**، ثم انقر على **Recheck Engine** للتحقق من الإصدارات المستخدمة. يُعدّ خيار `System PATH` مفيداً بشكل خاص لمستخدمي Android Studio أو Homebrew الذين يرغبون في مشاركة خادم `adb` نفسه على المنفذ `5037`.

إذا كنت تفضّل أو تحتاج إلى تثبيت الأدوات على مستوى النظام:

**Windows:**

</div>

<div dir="ltr">

```powershell
winget install Genymobile.scrcpy
```

</div>

<div dir="rtl">

**macOS:**

</div>

<div dir="ltr">

```bash
brew install scrcpy
```

</div>

<div dir="rtl">

*(يثبّت Homebrew أداة `scrcpy` مع `adb` عبر حزمة `android-platform-tools`.)*

**Linux (Debian / Ubuntu):**

</div>

<div dir="ltr">

```bash
sudo apt install scrcpy adb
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

على نظام macOS 15 (Sequoia) وما بعده، يتطلّب عرض الشاشة عبر Wi-Fi وWi-Fi ADB أيضاً منح إذن الشبكة المحلية (**System Settings -> Privacy & Security -> Local Network**).

### حماية Windows SmartScreen

مثبّتات الإصدارات التجريبية لنظام Windows غير موقّعة حالياً. إذا عرض Microsoft Defender SmartScreen رسالة **"Windows protected your PC"**، فانقر على **More info** ثم **Run anyway**.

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

## الحقوق والترخيص

تطبيق Mirandro واجهة مستقلة من طرف ثالث. تتضمّن حزم الإصدارات الجاهزة ملفات تنفيذية غير معدّلة من `scrcpy` v5.1 وAndroid Platform-Tools (`adb`) مرفقةً بإشعار الحقوق `THIRD_PARTY_LICENSES.txt`.

- **Mirandro:** مرخّص بموجب [رخصة MIT](LICENSE).
- **scrcpy:** من تطوير Genymobile ([https://github.com/Genymobile/scrcpy](https://github.com/Genymobile/scrcpy))، ومرخّص بموجب Apache License 2.0.
- **Android Platform-Tools (`adb`):** من تطوير Google ([https://developer.android.com/tools/releases/platform-tools](https://developer.android.com/tools/releases/platform-tools))، ومرخّص بموجب Apache License 2.0.
- **Ubuntu Font Family:** أصول خط اختيارية بموجب رخصة Ubuntu Font Licence 1.0 — راجع [Resources/Fonts/UBUNTU-FONT-LICENCE.txt](Resources/Fonts/UBUNTU-FONT-LICENCE.txt).

</div>
