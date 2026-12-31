# Mobile Dive: دليل البناء والتثبيت من Windows

نسخة خاصة من [PallavAg/mobile-dive](https://github.com/PallavAg/mobile-dive) (رخصة Apache 2.0). بقيت الحقوق والتراخيص الأصلية في [LICENSE](LICENSE) و[NOTICE](NOTICE). تغيّرت المعرفات وأُضيفت أدوات البناء فقط.

## الاستخدام اليومي

| الأمر | الوظيفة |
|---|---|
| `.\build-ios.ps1` | يبني نسخة Ad Hoc موقعة على GitHub Actions ويتابعها حتى تنتهي |
| `.\install-ios.ps1` | ينزّل آخر نسخة ناجحة ويتحقق منها ويثبتها ويشغّلها |
| `.\update-ios.ps1` | يجلب تحديثات المشروع الأصلي ويفحصها ويدمجها ثم يبني ويثبت |
| `.\update-ios.ps1 -CheckOnly` | يعرض التحديثات والملاحظات دون تغيير أي شيء |

إذا منع Windows تشغيل السكربت، فنفّذ في النافذة نفسها: `Set-ExecutionPolicy -Scope Process RemoteSigned`

## إعداد التوقيع (مرة واحدة)

1. في [App Store Connect](https://appstoreconnect.apple.com/access/integrations/api) أنشئ Team Key بصلاحية Admin، ونزّل ملف `.p8` إلى مكان خارج مجلد المشروع.
2. وصّل الآيفون بكابل USB وافتح قفله واضغط Trust.
3. نفّذ:

   ```powershell
   .\setup-signing.ps1 -KeyPath C:\path\AuthKey_XXXX.p8 -KeyId XXXX -IssuerId <issuer> -TeamId <team>
   ```

ينشئ السكربت المعرفات الثلاثة ويسجّل الآيفون ويحفظ مفتاح API في GitHub Secrets. توقّع Apple نسخ `adhoc` و`testflight` سحابيًا بشهادة تديرها هي، فلا تُنشأ شهادة توزيع ولا تُلغى أي شهادة.

يحفظ السكربت مفتاح فك تشفير النسخ في `%LOCALAPPDATA%\MobileDive\signing`. لا تشارك هذا المجلد. تنتهي صلاحية التوقيع خلال سنة، ويكفي بناء جديد لتجديدها.

## المعرفات

| الـ Target | المعرف | الوظيفة |
|---|---|---|
| MobileDive | `ai.alshaye.mobiledive` | التطبيق |
| MobileDiveRoute | `ai.alshaye.mobiledive.route` | الـ VPN المحلي |
| DiveControls | `ai.alshaye.mobiledive.Controls` | مركز التحكم وDynamic Island |

لا يوجد Broadcast Extension في المشروع، لأنه يلتقط الشاشة بـ ScreenCaptureKit من داخل التطبيق. ولا يستخدم App Groups.

## أوضاع البناء

- `unsigned`: للتأكد من سلامة الكود. لا يمكن تثبيته.
- `adhoc`: الوضع المعتاد للتثبيت على جهازك.
- `development`: يحتاج أولًا `setup-signing.ps1 -Kind development`.
- `testflight`: لا يرفع شيئًا إلا مع `-Upload`. لرفع بناء ناجح سابق دون إعادة بنائه، شغّل Upload to TestFlight من صفحة Actions برقم ذلك البناء.

كل بناء ناجح ينتج `MobileDive.xcarchive.zip` و`BuildReport.txt` و`SHA256SUMS.txt`، ومعها `MobileDive.ipa` في الأوضاع الموقعة. تبقى الملفات 30 يومًا.

المستودع عام، وملف IPA الموقّع يحوي UDID جهازك واسم صاحب الشهادة. لذلك تُرفع النسخ الموقعة مشفرة (`.enc`)، ويفكها `install-ios.ps1` بمفتاح محفوظ على جهازك فقط في `%LOCALAPPDATA%\MobileDive\signing`. احتفظ بنسخة احتياطية من هذا المجلد.

يعمل البناء على `xcode-27` من GitHub مع Xcode 27.3. البناء مجاني لأن المستودع عام، ولا يبدأ إلا يدويًا. إذا أعدته خاصًا فستُحسب دقائق macOS بأضعاف دقائق Linux.

## أول تشغيل على الآيفون (iOS 27 أو أحدث)

1. اتصل بشبكة Wi-Fi موثوقة، وافتح التطبيق واضغط **Pair this iPhone** واسمح بـ Local Network.
2. وافق على Mobile Dive في Settings ← Privacy & Security ← Developer Mode، وأعد التشغيل إن طُلب.
3. اضغط **Check connection** ووافق على الـ VPN المحلي، ثم جرّب **Test one tap**.
4. اختر مزوّد الذكاء الاصطناعي: **ChatGPT**، أو من **More options** اختر OpenRouter أو Local. يحتاج Local جهازًا بذاكرة 8 GB وتنزيل 2.6 GB وتجهيزًا من 10 إلى 40 دقيقة.
5. اضغط **Start Skydive** واسمح بالميكروفون واختر **Share Entire Screen**.

مع ChatGPT وOpenRouter تُرسل الشاشة المشتركة، بما فيها الإشعارات، وصوتك إلى المزوّد. أغلق أي شيء حساس قبل البدء. مع Local يبقى كل شيء على الجهاز.

### اختبار آمن

| الأمر | النتيجة المتوقعة |
|---|---|
| Open Calculator and multiply 47 by 29 | 1363 |
| افتح الآلة الحاسبة واضرب 25 في 40 | 1000 |

لا يذكر المشروع الأصلي دعمًا للأوامر الصوتية العربية، فاعتبر الاختبار الثاني تجربة. للكتابة بالعربية اختر **On-screen keyboard** من Settings ← Keyboard.

## المشاكل الشائعة

- **The job was not started because recent account payments have failed**: راجع Billing & plans في إعدادات GitHub.
- **خدمة USB لا تعمل**: افتح تطبيق Apple Devices ثم أعد توصيل الكابل.
- **رمز مثل MD-31 داخل التطبيق**: راجع [Docs/Troubleshooting.md](Docs/Troubleshooting.md).
