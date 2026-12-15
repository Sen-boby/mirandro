<p align="center">
  <a href="./README.md">English</a> · <a href="./README.id.md">Bahasa Indonesia</a> · <b>العربية</b>
</p>

<div dir="rtl">

# Mirandro

يُعَدّ Mirandro v2.0 واجهة سطح مكتب خفيفة ومتعددة المنصات لأداتي [`scrcpy`](https://github.com/Genymobile/scrcpy) و`adb`، مبنية باستخدام **Tauri v2 (Rust)** و**Svelte 5 + TypeScript + Tailwind CSS**. انطلاقاً من قاعدة شيفرة واحدة موحّدة لأنظمة **Windows وLinux وmacOS**، يوفّر التطبيق واجهة هادئة وأنيقة لعرض شاشة أجهزة Android والتحكم فيها وتسجيلها وإدارتها عبر USB أو Wi-Fi.

</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./assets/mirandro-v2-night.png" />
    <source media="(prefers-color-scheme: light)" srcset="./assets/mirandro-v2-daylight.png" />
    <img src="./assets/mirandro-v2-daylight.png" alt="واجهة سطح مكتب Mirandro v2.0 تعرض أدوات التحكم بالجهاز وإعدادات الجودة وبيانات القياس الحيّة" width="760" />
  </picture>
</p>

<div dir="rtl">

> **هل تبحث عن الإصدار v1.0؟** أُرشفت الشيفرة الأصلية للإصدار v1.0 المبني بـ SwiftUI لنظام macOS فقط في الفرع [`v1-macos-swift`](../../tree/v1-macos-swift).

## الميزات الرئيسية

- **محرّك مدمج بدون سطر أوامر (Zero-CLI):** تتضمن حزم التثبيت الرسمية نسختين غير معدّلتين من `scrcpy` v5.1 و`adb` جاهزتين فوراً دون الحاجة إلى إعداد عبر CMD أو PowerShell أو Terminal.
- **المظهران النهاري والليلي (Daylight & Night):** بدّل بسلاسة بين **System** و**Daylight** و**Night** عبر أداة التبديل في الشريط العلوي أو من **Advanced -> Appearance**.
- **اكتشاف أجهزة ADB عبر USB وWi-Fi مع فحص TCP مسبق:** يكتشف الأجهزة المتصلة عبر USB أو الشبكة اللاسلكية تلقائياً، ويجلب عنوان IP الخاص بهاتفك تلقائياً، كما يجري فحصاً سريعاً لإمكانية الوصول عبر TCP قبل بدء الجلسة.
- **إعدادات جودة جاهزة:** تنقّل بسلاسة بين **Saver** (`960p · 2M · 30fps`) و**Balanced** (`1080p · 3M · 60fps`) و**Sharp** (`1600p · 6M · 60fps`)، أو حدّد إعداداتك الخاصة عبر **Custom** (الحجم الأقصى، ومعدل البت للفيديو، والحد الأقصى للإطارات في الثانية).
- **التحكم في سطوع الجهاز (Device Brightness):** اضبط سطوع شاشة الهاتف مباشرةً من تبويب **Control** عبر شريط التمرير (`0%–100%`)، أو الإدخال الرقمي، أو زر **Auto** (متاح عندما يكون خيار **Turn screen off** غير مفعّل).
- **بيانات قياس حيّة:** عرض فوري لمعدل الإطارات (FPS)، وزمن الاستجابة (Ping)، ومستوى البطارية، وحالة الشحن، ودرجة حرارة الجهاز.
- **أيقونة شريط النظام (System Tray):** قائمة مدمجة تعرض حالة الجلسة مباشرةً مع اختصارات سريعة لإظهار النافذة أو إخفائها وبدء البث أو إيقافه.
- **تسجيل شاشة آمن بصيغة (`.mkv`):** سجّل جلسات عرض الشاشة في ملفات `.mkv` مع إنهاء سليم للعملية حتى يُغلق ملف الفيديو بنجاح دون تلف.
- **مُشغِّل التطبيقات على شاشة افتراضية (Virtual Display):** افتح تطبيقات Android منفردةً في نوافذ عرض افتراضية مستقلة دون إيقاظ الشاشة الرئيسية للهاتف أو مقاطعتها.
- **السحب والإفلات لتثبيت APK ونقل الملفات:** اسحب ملفات `.apk` وأفلتها في التطبيق لتثبيتها تلقائياً عبر `adb`، أو أفلت أي ملف آخر لإرساله مباشرةً إلى `/sdcard/Download/`.
- **لقطات شاشة بنقرة واحدة مع فتح المجلد:** التقط صوراً عالية الدقة بصيغة PNG تُحفظ مباشرةً على حاسوبك، وانتقل فوراً إلى الملف المحفوظ في Finder أو File Explorer أو مدير الملفات في Linux.
- **عرض كاميرا الهاتف مع الاتجاه والانعكاس:** بثّ الكاميرا الأمامية أو الخلفية لجهاز Android مباشرةً إلى سطح المكتب عبر `scrcpy` مع ضبط الاتجاه (`0°`، `90°`، `180°`، `270°`) وخيار **Flip** بتطبيق فوري ومباشر في **Control**، مع كتم ميكروفون الهاتف افتراضياً لمنع صدى السماعات.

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
2. انقر على **Refresh** في الشريط العلوي، ثم اختر جهازك من قائمة الأجهزة.
3. من تبويب **Control**، اختر إعداد الجودة المناسب: **Saver** (`960p · 2M · 30fps`)، أو **Balanced** (`1080p · 3M · 60fps`)، أو **Sharp** (`1600p · 6M · 60fps`)، أو **Custom**.
4. انقر على **Start Mirror** لفتح نافذة العرض المباشر للشاشة.

### الخطوة 3 — التحويل إلى الاتصال اللاسلكي (Wi-Fi ADB)

1. تأكّد من اتصال الهاتف والحاسوب بشبكة Wi-Fi نفسها بينما لا يزال الهاتف متصلاً عبر USB.
2. افتح تبويب **Advanced** وانقر على **Enable TCP/IP** (أو **Detect IP**) — سيفعّل Mirandro المنفذ `5555` ويملأ عنوان Wi-Fi IP الخاص بالهاتف تلقائياً.
3. افصل كابل USB، ثم انقر على **Probe** للتحقق من إمكانية الوصول أو **Connect Wi-Fi** للاتصال مباشرةً.
4. اختر الجهاز اللاسلكي من الشريط العلوي ثم انقر على **Start Mirror**.

### الخطوة 4 — تسجيل الشاشة وعرض الكاميرا

- **تسجيل الشاشة (`.mkv`):** فعّل خيار **Record (`.mkv`)** قبل بدء الجلسة. وعند الانتهاء، انقر على **Stop** حتى يرسل Mirandro إشارة إيقاف سليمة إلى `scrcpy` ويُحفظ ملف `.mkv` كاملاً دون تلف.
- **عرض الكاميرا واتجاهها وانعكاسها (Android 12 فأحدث):** بدّل **Video Source** إلى **Front Camera** أو **Back Camera** قبل النقر على **Start Mirror** لبثّ الكاميرا مباشرةً إلى سطح المكتب. استخدم خيارات الاتجاه (`0°`، `90°`، `180°`، `270°`) وزر **Flip** في تبويب **Control** — تُطبّق التغييرات فوراً أثناء جلسة الكاميرا النشطة. يُكتم صوت ميكروفون الهاتف افتراضياً لمنع صدى السماعات؛ وإذا كنت تستخدم سماعات الرأس، يمكنك تفعيل خيار **Camera Mic Audio** اختيارياً.

### الخطوة 5 — الأدوات اليومية

- **سطوع الجهاز (Device Brightness):** من تبويب **Control**، عدّل سطوع شاشة الهاتف باستخدام شريط التمرير (`0%–100%`)، أو أدخل النسبة المئوية مباشرةً في الحقل الرقمي، أو فعّل السطوع التلقائي عبر زر **Auto** عندما يكون **Turn screen off** غير مفعّل.
- **المظهر النهاري والليلي (Daylight & Night):** بدّل بين **System** و**Daylight** و**Night** في أي وقت من أداة التبديل في الشريط العلوي أو عبر **Advanced -> Appearance**.
- **تبويب Apps:** انقر على **Refresh**، وابحث عن التطبيق المثبّت، ثم انقر عليه لتشغيله داخل **Virtual Display** مستقل دون إيقاظ الشاشة الرئيسية للهاتف أو مقاطعتها. *(ملاحظة أمان: تجنّب تشغيل تطبيقات VPN أو التحكم بها — مثل `com.tailscale.ipn` — أثناء جلسة اتصال عن بُعد نشطة، لأن تعطّل الـ VPN قد يؤدي إلى قطع اتصالك.)*
- **تبويب Files:** اسحب ملفات `.apk` وأفلتها في منطقة الإفلات لتثبيتها تلقائياً عبر `adb`، أو أفلت أي ملف آخر لإرساله مباشرةً إلى `/sdcard/Download/`.
- **لقطات الشاشة وفتح المجلد:** انقر على **Screenshot** في **Top Bar** أو في تبويب **Control** أو **Files** لحفظ لقطة شاشة بدقة كاملة بصيغة `.png`، ثم انقر على **Open Folder** لعرض الملف المحفوظ مباشرةً في Finder أو File Explorer أو مدير الملفات في Linux.
- **أيقونة شريط النظام (System Tray):** استخدم أيقونة Mirandro في شريط النظام لمتابعة حالة الجلسة الحيّة، أو إظهار النافذة الرئيسية وإخفائها، أو بدء البث وإيقافه، أو إنهاء التطبيق بشكل سليم.

## اختياري: الرجوع إلى System PATH وللمستخدمين المتقدمين

لن يحتاج معظم المستخدمين إلى التعامل مع أدوات سطر الأوامر إطلاقاً. ومع ذلك، يدعم Mirandro استخدام الملفات التنفيذية المثبّتة على النظام لسيناريوهات الاستخدام المتقدمة:

- **الرجوع التلقائي المتكامل (Atomic Fallback):** في توزيعات Linux التي تختلف فيها المكتبات المشتركة أو في البيئات المقيّدة التي يتعذّر فيها تشغيل الملفات المدمجة، ينتقل Mirandro تلقائياً إلى استخدام `scrcpy` و`adb` من `System PATH` كزوج متكامل واحد.
- **تبديل مصدر المحرّك يدوياً (Engine Source):** افتح تبويب **Advanced** للتبديل في خيار **Engine Source** بين **`Auto (Bundled)`** و**`System PATH`**، ثم انقر على **Recheck Engine** لإعادة فحص الأدوات النشطة. يُعدّ خيار `System PATH` مفيداً بشكل خاص لمستخدمي Android Studio أو Homebrew الذين يرغبون في مشاركة خادم `adb` نفسه على المنفذ `5037`.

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
