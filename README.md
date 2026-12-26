# BharatLens AI 🛒🔊

**BharatLens AI** is an accessible, voice-guided packaged-product label scanner and personalized food safety assistant designed for visually impaired, elderly, and health-conscious consumers. Built for **Smart India Hackathon (SIH) 2026**, the app combines live on-device AI label detection, two-stage cropped OCR & translation, multi-database barcode lookup, continuous multilingual hands-free voice control, and personalized health & allergy screening.

---

## 🌟 Key Features

### 1. 🎯 Real-Time Live AI Camera Label Scanner
- **Live Label Detection & Cyan ROI Box**: Streams CameraX frames into on-device **Google ML Kit Text Recognition**, detects the ingredients / nutrition table region in real time, and draws a live cyan bounding box over the label.
- **OCR-Tolerant Label & Table Matching**: Identifies label regions using fuzzy anchors (`Ingredients`, `Composition`, `सामग्री`, `উপাদান`, `Nutrition`, `Facts`, `Allergen`, `Contains`, `Energy`, `Protein`, `Sugars`, `Sodium`, `Saturated Fat`, `Trans Fat`, `Cholesterol`, `kcal`, `RDA`, `MRP`, `Net Wt/Qty`, `Best Before`, `Exp/Mfg`, `FSSAI`, `Batch`), numeric unit density, and comma-dense ingredient blocks.
- **Continuous Voice Guidance Until Detected**: Periodically speaks rotating positioning prompts (every ~4.8 s) until a label is found:
  - *"Label not detected. Move the camera slightly or flip the product."*
  - *"Still searching for the ingredients or nutrition table. Slowly rotate the package."*
  - *"No label in view. Flip the product to the back side and hold steady."*
- **Auto-Capture & Camera Controls**: Auto-captures once the label is confirmed (with haptic feedback), and provides **1x / 1.5x / 2x** zoom chips, autofocus/auto-exposure, **tap-to-focus** with visual ring, **flashlight toggle**, and a **Capture Now** manual button.
- **Safe Frame Processing & Snapshot Fallback**: Handles `NV21` (with padding stripping) and 3-plane `YUV_420_888` conversion with independent U/V strides, and automatically falls back to periodic snapshot AI detection if a device's CameraX stream stalls or fails.

### 2. 📷 Two-Stage Label Box / Table OCR Scanner
- **Camera & Gallery Support**: Works with both the live AI label scanner and static gallery photos.
- **Two-Stage ROI Extraction & Cropped 2nd-Pass OCR**:
  1. Detects the label box / nutrition table cluster, dims background clutter, and draws a **cyan ROI bounding box** on the captured preview image.
  2. Physically crops the photo to the detected label box and runs a **second full-resolution ML Kit OCR pass** so small printed ingredients are read more accurately.
  3. Reconstructs table rows top-to-bottom and left-to-right, rejoins hyphenated wrapped words, and supplements with **Devanagari OCR** when Hindi is selected.
- **Extracted Details**:
  - **Product Name**
  - **Detected Ingredients List** (displayed as chips with conflicting items **highlighted in red**)
  - **Allergen Advice / `Contains:` Box**
  - **Label Nutrition Values** (`Energy`, `Protein`, `Carbs`, `Total Sugars`, `Added Sugars`, `Total Fat`, `Saturated Fat`, `Trans Fat`, `Sodium`, `Salt`)
  - **Net Quantity / Weight**
  - **Maximum Retail Price (MRP / Retail Price)**
  - **Manufacturing & Expiry / Best Before Dates**
  - **Manufacturer, Packer & Marketer Text**
- **Transparent Raw View & Concise Speech**: Shows extracted label-box text separately from ignored background text, and speaks a concise summary (**Net Quantity + Safety Verdict**).
- **Negation-Aware Screening**: Strips phrases like *"gluten-free"*, *"sugar-free"*, *"no added sugar"*, and *"0g trans fat"* before flagging to reduce false positives.

### 3. 🎙️ Continuous Hands-Free Voice Control (Home Screen)
- **Instant Toggle (`Voice` Button)**: Tapping **Voice** immediately starts continuous listening without reading a long prompt first, shows a **live sound-level pulsing mic indicator**, displays the resolved speech locale and last executed action, and pauses automatically while TTS is speaking or when opening the barcode scanner.
- **Instant Partial-Command Execution**: Unambiguous commands trigger immediately without waiting for Android's silence timeout.
- **Multilingual Command Matching**: Understands commands in **English**, **Hindi** (Devanagari & Hinglish), and **Bengali** (Bengali script).
- **Expandable `Voice Commands List` Dropdown**: Shows all **15 accepted commands** (each row is also tappable):
  - *"Scan label"* / *"Scan product"* – Open live AI label scanner
  - *"Scan barcode"* – Open voice-guided barcode scanner
  - *"Gallery"* / *"Upload photo"* – Pick a label photo from gallery
  - *"Repeat"* / *"Read result"* – Re-read latest scan result
  - *"Stop talking"* / *"Quiet"* – Stop current speech playback
  - *"Quantity"* / *"Weight"* – Read detected net quantity
  - *"Price"* / *"MRP"* – Read detected price
  - *"Ingredients"* – Read detected ingredients & allergen advice
  - *"Warnings"* / *"Missing"* – Read missing label fields
  - *"Health profile"* / *"Profile"* – Open health profile sheet
  - *"History"* – Open session scan history
  - *"Settings"* / *"Language"* – Open language & accessibility settings
  - *"Close"* / *"Back"* – Dismiss any open popup sheet
  - *"Help"* – Hear command summary
  - *"Stop voice"* / *"Voice off"* – Disable continuous voice mode

### 4. 🔎 Voice-Guided Barcode Scanner
- **Continuous Guidance Until Detected**: Speaks rotating prompts every ~5.2 s until a barcode is captured (*"Barcode not detected. Move the camera slightly."*, *"Still looking for the barcode. Flip the product or move a little closer."*, *"No barcode in view. Check the back or side of the package."*).
- **Multilingual Background Voice Commands**: Listens continuously for *"scan again"*, *"repeat"*, *"flashlight"* / *"torch"*, *"back"* / *"close"*, and *"help"* in English, Hindi, and Bengali.
- **Parallel Multi-Database Lookup Engine** ([food_product_api_service.dart](lib/food_product_api_service.dart)):
  - **Open Food Facts Family** (parallel batches across `world`, `in`, `us`, `uk`, `fr`, `de`, `openbeautyfacts`, `openproductsfacts`, `openpetfoodfacts`, v2/v0 & CGI/v2 search)
  - **FoodRepo** (`www.foodrepo.org`)
  - **UPCitemdb** Lookup & Search API
  - **USDA FoodData Central** (optional via `USDA_API_KEY`)
  - **EANData** Open GTIN Database
  - Automatic enrichment merging for partial records and **barcode normalization** (raw, stripped zeros, 12-digit UPC-A ↔ 13-digit EAN-13, 8-digit UPC-E expansion, GTIN-14 padding).
- **Product Result View**: Rounded thumbnail, **Nutri-Score A–E badge**, color-coded **Safety Verdict Card** (Red / Amber / Green), striped **Nutrition per 100 g** card with `HIGH` badges, ingredients, declared allergens, and hidden empty optional fields.

### 5. 👤 User Health Profile & Personalized Evaluation
- **Profile Details**: Saves **Name**, **Age**, **Height (cm)**, **Weight (kg)**, **Dietary Preference** (`Vegetarian` / `Vegan` / none), and **Allergies** (quick-add `FilterChip`s + comma-separated input).
- **Numeric Health Conditions** (with live color-coded status indicators):
  - **Blood Pressure (`mmHg`)**: Systolic / Diastolic — flags **High** at `>= 130/80` (elevated at `120–129 / <80`).
  - **Total Cholesterol (`mg/dL`)**: Flags **Borderline High** (`200–239`) and **High** (`>= 240`).
  - **Fasting Blood Sugar (`mg/dL`)**: Flags **High / Diabetic** (`>= 126`) and **Elevated** (`100–125`).
- **Word-Boundary Allergen Cross-Checking**: Uses shared synonym matching (`BarcodeScannerScreen.allergenSynonyms`) with whole-term regex matching so `"nut"` won't falsely match `"nutrition"` and `"egg"` won't match `"veggie"`.
- **Personalized & General Nutrition Thresholds** (per 100 g):
  - **Profile-specific (`NOT SAFE FOR YOU`)**: Sugar **`> 5.0 g`** (high sugar/diabetic), Sodium **`> 0.3 g`** / Salt **`> 0.75 g`** (high BP), Saturated fat **`> 3.0 g`** (high cholesterol), plus allergy and vegetarian/vegan ingredient conflicts.
  - **General caution (`TRY TO AVOID`)**: Sugar **`> 12.0 g`**, Sodium **`> 0.5 g`**, Salt **`> 1.2 g`**, Saturated fat **`> 4.0 g`**.

### 6. 🗣️ Multilingual UI & Accessibility
- **Material 3 Light & Dark Theme**: High-contrast deep teal-navy (`#0B5D6B`) palette, generous touch targets, and TalkBack/VoiceOver `Semantics` labels & live regions.
- **Languages Supported**: **English**, **Hindi** (`hi-IN`), and **Bengali** (`bn-IN`) with automatic installed-locale resolution and cached on-device **ML Kit Translation**.
- **Session Scan History**: Quick recent-scans preview on home plus a full history modal sheet.

---

## 🏗️ Tech Stack & Dependencies

| Category | Technology / Package | Description |
| :--- | :--- | :--- |
| **Framework** | [Flutter](https://flutter.dev) (Dart SDK `>=3.3.0 <4.0.0`) | Cross-platform mobile development |
| **Live Camera Viewfinder** | `camera` (`^0.11.0+1`) | Real-time video frame streaming, zoom & focus |
| **OCR Recognition** | `google_mlkit_text_recognition` (`^0.15.0`) | On-device Latin & Devanagari OCR |
| **Translation** | `google_mlkit_translation` (`^0.13.0`) | Cached on-device offline translation |
| **Barcode Scanning** | `mobile_scanner` (`^6.0.11`) | Barcode detection & torch control |
| **Text-To-Speech (TTS)** | `flutter_tts` (`^4.2.2`) | Multilingual voice guidance & readouts |
| **Speech-To-Text (STT)** | `speech_to_text` (`^7.0.0`) | Continuous hands-free voice commands |
| **Networking** | `http` (`^1.6.0`) | Parallel multi-database REST API lookups |
| **Storage** | `shared_preferences` (`^2.3.5`) | Local persistence for profile & settings |
| **Haptics** | `vibration` (`^3.1.3`) | Tactile feedback on detection & commands |
| **Image Picker** | `image_picker` (`^1.1.2`) | Gallery image selection for label OCR |

---

## 📂 Project Structure

```text
bharatlens_ai/
├── android/                            # Native Android config, permissions & <queries>
├── lib/
│   ├── main.dart                       # Home UI, two-stage ROI OCR, continuous voice control & health profile
│   ├── live_label_scanner_screen.dart  # Live AI camera label detector, focus/zoom & cyan ROI overlay
│   ├── barcode_scanner_screen.dart     # Voice-guided barcode scanner, shared matchers & safety evaluator
│   └── food_product_api_service.dart   # Parallel multi-source barcode lookup & normalization engine
├── pubspec.yaml                        # Flutter dependencies & SDK constraints
└── README.md                           # Project documentation
```

---

## 🚀 Getting Started

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (`>=3.3.0`)
- Android Studio or VS Code
- Android device or emulator with Camera and Microphone permissions

### Installation & Setup

1. **Clone the Repository**:
   ```bash
   git clone https://github.com/Subhodeep-Ghosh-21/BharatLens-AI.git
   cd bharatlens_ai
   ```

2. **Install Dependencies**:
   ```bash
   flutter pub get
   ```

3. **(Optional) Configure USDA API Key**:
   ```bash
   flutter run --dart-define=USDA_API_KEY=YOUR_USDA_API_KEY
   ```

4. **Run the Application**:
   ```bash
   flutter run
   ```

> **Windows Multi-Drive Note**: `android/gradle.properties` includes `kotlin.incremental=false` to prevent Kotlin incremental cache crashes when the project and Pub cache are on different drives (e.g. `A:\` and `C:\`).

---

## 📱 Permissions & Android Queries

Defined in `android/app/src/main/AndroidManifest.xml`:
- `android.permission.CAMERA` – Live AI label detection, photo capture, and barcode scanning.
- `android.permission.RECORD_AUDIO` – Continuous hands-free voice command recognition.
- `android.permission.INTERNET` – Multi-database barcode product lookups.
- `android.permission.VIBRATE` – Haptic feedback on detection and voice actions.
- `<queries>` for `android.intent.action.TTS_SERVICE` and `android.speech.RecognitionService` (required on Android 11+ / API 30+).

> **Tip**: For best Hindi and Bengali voice recognition, install the Hindi and Bengali offline speech packs in your phone's Google Speech Recognition settings.

---

## 📜 Prototype Disclaimer

This application is a prototype developed for **Smart India Hackathon (SIH) 2026**. It uses optical character recognition, on-device heuristics, open web product databases, and keyword screening for basic guidance. Database information can be incomplete or outdated, and missing allergen data does not guarantee allergen-free food. Always verify important product label details manually.
