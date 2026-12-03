# OcuScan AI — فاحص العين الذكي

**هاكاثون شِراع 2026 · مسار الصحة وجودة الحياة**

تطبيق جوال يفحص العين بكاميرا الهاتف وبالذكاء الاصطناعي. يكشف مبدئياً عن **فقر الدم (الأنيميا)، والصفار (اليرقان)، والتهاب الملتحمة**، ويقيس **حدة الإبصار** وأرقام النظارة التقريبية دون أجهزة طبية. يمكن دعمه بحساسات اختيارية رخيصة (ESP32).

> ⚠️ أداة فحص مبدئي وتوعية، وليست جهازاً طبياً معتمداً ولا بديلاً عن الطبيب.

---

## 1. المشكلة

في المناطق محدودة الموارد يتأخر اكتشاف أمراض شائعة تظهر علاماتها في العين. شحوب باطن الجفن يدل على فقر الدم، واصفرار بياض العين يدل على الصفار، واحمرار الملتحمة يدل على التهابها. ضعف النظر غير المصحَّح أيضاً يمر دون تشخيص. السبب أن الفحص يتطلب الوصول إلى طبيب أو مختبر. في المقابل، الهاتف الذكي متوفر في يد الجميع تقريباً.

## 2. الحل

| الميزة | الوصف | يحتاج إنترنت؟ |
|---|---|---|
| **التشخيص بالذكاء الاصطناعي** | صورة للعين (+ قراءات حساسات اختيارية) ← نموذج تعلّم عميق يصنّف 4 حالات مع نسبة ثقة وخريطة Grad-CAM توضّح أين نظر النموذج | نعم (سيرفر الـAI) |
| **قياس النظر** | حدة الإبصار بحرف E (منهج WHOeyes/Peek)، HOTV للأطفال، الإبصار القريب، أمسلر، الاستجماتيزم، التباين، الألوان، وأرقام نظارة تقريبية (SPH/CYL/AXIS/ADD) | **لا**، يعمل بالكامل على الهاتف |
| **قياس المسافة تلقائياً** | الكاميرا الأمامية + ML Kit تقيس بُعد الوجه عن الشاشة أثناء الفحص | لا |
| **حساسات ESP32 (اختياري)** | MAX30102 (الهيموغلوبين التقديري، SpO2، النبض) وAS7341 (حساس لون طيفي بـ8 قنوات) عبر Bluetooth أو WiFi، تُدمج مع الصورة | لا |
| **وضع الطبيب ووضع الفرد** | ملفات مرضى، سجل فحوص، رسوم تطور الحالة، تقارير PDF عربية | لا |
| **إرشاد صوتي عربي ودليل مصوّر** | يشرح طريقة الفحص خطوة بخطوة دون إنترنت | لا |

## 3. أين يُستخدم الذكاء الاصطناعي، وماذا يضيف؟

| المكوّن | تقنية الذكاء الاصطناعي | بدون الذكاء الاصطناعي | مع الذكاء الاصطناعي |
|---|---|---|---|
| تصنيف الحالة من صورة العين | **VisionFirstModel**: EfficientNet-V2-S (مدرَّب مسبقاً على ImageNet) + مُرمِّز حساسات، دمج 70% صورة / 30% حساسات | تقدير بالعين المجردة، غير دقيق ويعتمد على خبرة الفاحص | تصنيف 4 حالات بنسبة ثقة. دقة 99.5% وmacro-F1 = 0.995 على مجموعة الاختبار ([التقرير](Dev_Package/result/vision_first_audit_v2/enhanced_audit_report.txt)) |
| تفسير القرار | **Grad-CAM + Saliency** + تحليل مساهمة كل مصدر (صورة/حساس) | "صندوق أسود" | خريطة حرارية تُظهر المنطقة التي اعتمد عليها النموذج، ونص تفسيري طبي |
| رفض الصور غير الصالحة | استخراج الصُّلبة (sclera) + عتبة ثقة **85%** | يُشخَّص أي إدخال | يُرفض الإدخال الضعيف ويُطلب إعادة التصوير بدل إعطاء نتيجة خاطئة |
| كشف منطقة العين | **YOLO** (ultralytics) مدرَّب على صور العين | قص يدوي | تحديد تلقائي لمنطقة العين (مقاييس التدريب في `Dev_Package/models/`) |
| قياس المسافة في فحص النظر | **Google ML Kit Face Detection** | مسطرة يدوية | ضبط حجم الحرف تلقائياً حسب المسافة الحقيقية |
| قراءة نتائج EyeQue | **ML Kit Text Recognition** (OCR) | إدخال يدوي | مسح شاشة النتائج واستيراد الأرقام تلقائياً |

**ملاحظة صادقة عن حدود النموذج:** اختبار البيانات خارج التوزيع (صور ليست عيوناً) أظهر أن النموذج وحده لا يرفضها. لذلك يطبّق التطبيق فحص وجود العين وعتبة ثقة 85% قبل عرض أي نتيجة.

## 4. البنية

```mermaid
flowchart LR
    A[كاميرا الهاتف] --> B[استخراج الصُّلبة<br/>وفحص وجود العين]
    S[حساسات ESP32<br/>اختياري] -->|WiFi / BLE| C
    B -->|صورة صالحة| C[تطبيق Flutter]
    C -->|POST /predict| D[سيرفر FastAPI<br/>VisionFirstModel]
    D -->|التصنيف + الثقة| C
    C -->|POST /explain| E[Grad-CAM]
    E --> C
    C --> F[النتيجة + التفسير<br/>+ تقرير PDF]
    G[تبويب قياس النظر<br/>يعمل دون إنترنت] --> F
```

## 5. محتويات المستودع

```
flutter_app/                 تطبيق الجوال (Android / Linux)
  lib/core/                  الخدمات: الاستدلال، الحساسات، PDF، قاعدة البيانات
  lib/features/diagnosis/    مسار التشخيص بالصورة
  lib/features/vision/       تبويب قياس النظر (يعمل دون إنترنت)
  packages/vision_native/    إضافة Android: كثافة الشاشة، السطوع، عدسة الكاميرا
Dev_Package/
  AI_Training/               تدريب وتقييم وتصدير النموذج + سيرفر الاستدلال
  Sensors/                   برنامج ESP32 (PlatformIO/Arduino)
  models/                    مقاييس تدريب كاشف العين YOLO
  result/                    تقارير تدقيق النموذج والرسوم
samples/                     بيانات تجريبية وسكربت لاختبار السيرفر
```

## 6. التشغيل

### أ) تطبيق الجوال

المتطلبات: **Flutter 3.38 أو أحدث** (Dart 3.10+) وAndroid SDK. أقل إصدار Android مدعوم هو 8.0 (API 26).

```bash
cd flutter_app
flutter pub get
# جرّب على المحاكي (يتصل بالسيرفر على جهازك عبر 10.0.2.2)
flutter run
# أو ابنِ APK مع عنوان سيرفرك
flutter build apk --release --split-per-abi \
  --dart-define=AI_SERVER_URL=https://your-server/eye-api
```

- عنوان السيرفر لا يُكتب في الكود. يُمرَّر وقت البناء عبر `--dart-define`، ويمكن تغييره من داخل التطبيق.
- تبويب **قياس النظر** يعمل فوراً دون سيرفر ودون إنترنت.

### ب) سيرفر الذكاء الاصطناعي

```bash
cd Dev_Package/AI_Training
python -m venv .venv && source .venv/bin/activate   # Windows: .venv\Scripts\activate
pip install -r requirements.txt
# حمّل الأوزان إلى المكان الصحيح:
mkdir -p models/trained
curl -L -o models/trained/vision_first_model.pt \
  https://github.com/Andhsg/medical-eye-scanner/releases/download/v1.0-shiraa/vision_first_model.pt
python src/explainability/gradcam_server.py          # http://localhost:8765/eye-api
```

السيرفر يوفّر `GET /health` و`POST /predict` و`POST /explain`. هذه هي المسارات نفسها التي يستدعيها التطبيق.

> **أوزان النموذج** لا تُحفظ داخل المستودع بسبب حجمها. حمّلها من [Release v1.0-shiraa](https://github.com/Andhsg/medical-eye-scanner/releases/tag/v1.0-shiraa): `vision_first_model.pt` (نموذج التشخيص) و`best.pt` (كاشف العين YOLO).

### ج) حساسات ESP32 (اختياري)

```bash
cp Dev_Package/Sensors/src/secrets.example.h Dev_Package/Sensors/src/secrets.h
# عدّل اسم الشبكة وكلمة السر في secrets.h، ثم ارفع main.cpp بـ PlatformIO أو Arduino IDE
```

يعمل الـESP32 كنقطة وصول WiFi ويبث القراءات عبر WebSocket على `ws://192.168.4.1:81`.

### د) إعادة التدريب (اختياري)

```bash
cd Dev_Package/AI_Training
# البيانات: data/processed/{train,val,test}/{anemia,jaundice,conjunctivitis,normal}/*.jpg
python src/training/train_vision_first.py
python src/evaluation/vision_first_audit_v2.py
```

يمكن تغيير كل المسارات بمتغيرات البيئة. راجع `config/settings.py`.

## 7. البيانات التجريبية

- `samples/sensor_readings.json`: قراءات حساسات **اصطناعية** لكل حالة، ونفس ملفات التعريف المستخدمة في التدريب. لا توجد بيانات مرضى حقيقية في المستودع.
- `samples/test_predict.py`: يرسل صورة وقراءة إلى السيرفر ويطبع النتيجة.

```bash
python samples/test_predict.py eye.jpg jaundice
```

## 8. سيناريوهات الاختبار

| # | السيناريو | المدخلات | المخرجات المتوقعة |
|---|---|---|---|
| 1 | **قياس حدة الإبصار دون إنترنت** | قياس النظر ← «هل نظري سليم؟». يجيب المستخدم عن اتجاه حرف E على مسافة يقيسها التطبيق بالكاميرا الأمامية، لكل عين على حدة | نتيجة Snellen/logMAR لكل عين، وتصنيف WHO لضعف البصر، وتوصية بالإحالة إن لزم، وتقرير PDF. لا اتصال بالإنترنت إطلاقاً |
| 2 | **تشخيص صورة عين بالذكاء الاصطناعي** | صورة واضحة لعين ببياض مصفرّ + ملف الحساسات `jaundice` (أو `default_image_only` دون حساسات) | `jaundice` بنسبة ثقة ≥ 85%، مع خريطة Grad-CAM على منطقة الصُّلبة، ونسبة مساهمة الصورة مقابل الحساسات، ونص تفسيري |
| 3 | **رفض إدخال غير صالح** | صورة ليست عيناً (جدار، ورقة) أو صورة عين مظلمة أو مهتزة | يفشل فحص وجود العين أو تقل الثقة عن 85% ← يعرض التطبيق «غير حاسم» ويطلب إعادة التصوير بدل إعطاء تشخيص خاطئ |

## 9. الأدوات والمكتبات والمصادر المفتوحة

**التطبيق (Flutter):** flutter_bloc، camera، image_picker، image، google_mlkit_face_detection، google_mlkit_text_recognition، flutter_blue_plus، web_socket_channel، fl_chart، sqflite، pdf، printing، google_fonts، flutter_animate، flutter_tts، local_auth، shared_preferences، share_plus، permission_handler، file_picker، http، crypto، wakelock_plus، font_awesome_flutter. القائمة الكاملة في `flutter_app/pubspec.yaml`. خطوط Noto Sans / Noto Sans Arabic (رخصة OFL).

**الذكاء الاصطناعي (Python):** PyTorch، torchvision (EfficientNet-V2-S بأوزان ImageNet)، ultralytics (YOLO)، albumentations، scikit-learn، OpenCV، ONNX / ONNX Runtime، FastAPI، Uvicorn، matplotlib، seaborn. القائمة في `Dev_Package/AI_Training/requirements.txt`.

**العتاد:** ESP32 بإطار Arduino، حساس MAX30102 (مكتبة SparkFun MAX3010x)، حساس AS7341 (مكتبة Adafruit AS7341)، ومكتبات WebSockets وESP32 BLE.

**مناهج مرجعية:** فحص حدة الإبصار مستوحى من منهجيتي WHOeyes وPeek Acuity. استيراد نتائج EyeQue VisionCheck يدوي أو بمسح الشاشة، دون ربط بالجهاز.

**أدوات ذكاء اصطناعي استُخدمت في البناء:** Claude (Anthropic) لمراجعة الكود وتنظيفه من البيانات الحساسة وتجهيز التوثيق.

## 10. الخصوصية والأمان

- لا توجد في المستودع مفاتيح API ولا كلمات مرور ولا عناوين سيرفرات ولا بيانات شخصية.
- بيانات المرضى تُحفظ محلياً على الهاتف (SQLite)، وكلمات المرور تُخزَّن مُجزّأة (SHA-256)، مع قفل PIN وبصمة.
- الصور تُرسل إلى سيرفر الاستدلال للتحليل فقط.

## 11. الفريق

عمّار · محمد · نجم · تركي · محمد

---

**الترخيص:** جميع الحقوق محفوظة لفريق المشروع (وفق سياسة الملكية الفكرية لهاكاثون شِراع 2026).
