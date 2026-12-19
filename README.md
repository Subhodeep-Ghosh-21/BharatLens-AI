# PackSureAI 🛒🔊

**PackSureAI** is an accessible, voice-guided packaged-product label scanner and personalized food safety assistant designed for visually impaired, elderly, and health-conscious consumers. Built for **Smart India Hackathon (SIH) 2026**, the app combines on-device machine learning (OCR & translation), multi-database barcode search engines, continuous hands-free voice assistance, and personalized health & allergy cross-checking.

---

## 🌟 Key Features

### 1. 📷 Accessible Product Label OCR Scanner
- **Camera & Gallery Text Recognition**: Powered by Google ML Kit Text Recognition to extract text from product labels.
- **Smart Field Parsing**: Automatically identifies critical product information:
  - **Product Name**
  - **Maximum Retail Price (MRP / Retail Price)**
  - **Net Quantity / Weight**
  - **Manufacturer, Packer & Marketer Text**
  - **Manufacturing & Expiry / Best Before Dates**
- **Screening Warnings**: Highlights missing mandatory label fields.

### 2. 🎙️ Automatic Voice-Guided Barcode Scanner
- **Continuous Hands-Free Guidance**: Provides spoken instructions to help users center barcodes in front of the camera.
- **Live Background Voice Commands**: Automatically listens for continuous voice commands without needing button presses:
  - *"flashlight"* / *"torch"* – Toggles camera flash.
  - *"repeat"* / *"read again"* – Re-reads product details or warnings.
  - *"scan again"* / *"restart"* – Restarts camera scan.
  - *"back"* / *"close"* – Closes the scanner.
  - *"help"* – Lists available voice commands.
- **Instant Audio & Haptic Feedback**: Vibrates and announces instantly upon barcode detection (*"Barcode detected. Looking up product information."*).

### 3. 🌐 Multi-Database Barcode API Engine
Queries **14+ global & regional food and consumer goods databases** with automatic multi-source data merging:
- **Open Food Facts Family**:
  - Global Node (`world.openfoodfacts.org`)
  - India Regional Node (`in.openfoodfacts.org`)
  - United States Node (`us.openfoodfacts.org`)
  - United Kingdom Node (`uk.openfoodfacts.org`)
  - France Node (`fr.openfoodfacts.org`)
  - Germany Node (`de.openfoodfacts.org`)
  - Open Beauty Facts (`world.openbeautyfacts.org` - Cosmetics & Toiletries)
  - Open Products Facts (`world.openproductsfacts.org` - General Consumer Items)
  - Open Pet Food Facts (`world.openpetfoodfacts.org` - Pet Foods)
  - Open Food Facts Advanced Search API (`/api/v2/search`)
- **FoodRepo Database**: Swiss & European food registry (`www.foodrepo.org`).
- **UPCitemdb API**: Commercial EAN/UPC barcode lookup and search API.
- **USDA FoodData Central**: Direct GTIN/UPC lookup on USDA Branded Foods.
- **EANData Open Database**: Open GTIN database lookup.

#### 🔄 Automatic Barcode Normalization & Variant Generation
Automatically converts and tests structural variations for every barcode:
- Raw barcode digits
- Stripped leading zeros
- 12-digit UPC-A ↔ 13-digit EAN-13 conversions
- 8-digit UPC-E expansion to 12-digit UPC-A
- 14-digit GTIN zero-padding

### 4. 👤 User Health Profile & Personalized Food Evaluation
- **Health Profile Setup**: Save **Name**, **Age**, **Height**, **Weight**, and **Allergies** (e.g. *peanuts, dairy, gluten, soy*).
- **⚠️ Automated Allergy Cross-Checking**: Scans product ingredients and allergens against user allergies and triggers a **CRITICAL ALLERGY WARNING** if a match is detected.
- **🥗 Food Quality & Health Assessment**:
  - **Nutri-Score Rating** (A to E health scale).
  - **Sugar Alert**: Flags high sugar content (>15g per 100g).
  - **Sodium Alert**: Flags high salt/sodium content (>0.6g per 100g).
- **Voice Readout**: Reads personalized health recommendations aloud.

### 5. 🗣️ Multilingual Support & Screen Reader Accessibility
- **Languages Supported**: **English**, **Hindi** (`hi-IN`), and **Bengali** (`bn-IN`).
- **On-Device Translation**: Uses Google ML Kit Translation for offline text translation.
- **Full Semantics Integration**: Accessibility tags on all UI components for TalkBack and VoiceOver.
- **Scan History**: Session scan history modal sheet.

---

## 🏗️ Tech Stack & Dependencies

| Category | Technology / Package |
| :--- | :--- |
| **Framework** | [Flutter](https://flutter.dev) (Dart SDK `>=3.3.0 <4.0.0`) |
| **OCR Recognition** | `google_mlkit_text_recognition` (^0.15.0) |
| **Translation** | `google_mlkit_translation` (^0.13.0) |
| **Barcode Scanning** | `mobile_scanner` (^6.0.11) |
| **Text-To-Speech (TTS)** | `flutter_tts` (^4.2.2) |
| **Speech-To-Text** | `speech_to_text` (^7.0.0) |
| **Networking** | `http` (^1.6.0) |
| **Storage** | `shared_preferences` (^2.3.5) |
| **Haptics** | `vibration` (^3.1.3) |
| **Image Picker** | `image_picker` (^1.1.2) |

---

## 📂 Project Structure

```text
packsureai/
├── android/                   # Native Android configuration & permissions
├── lib/
│   ├── main.dart              # Main app entry point, OCR scanner, User Profile & Settings
│   ├── barcode_scanner_screen.dart # Voice-guided barcode scanner UI & health evaluator
│   └── food_product_api_service.dart # Multi-source barcode lookup engine
├── pubspec.yaml               # Flutter dependencies & assets configuration
└── README.md                  # Project documentation
```

---

## 🚀 Getting Started

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) installed (version `>=3.3.0`)
- Android Studio or VS Code
- Android Device or Emulator with Camera and Microphone permissions

### Installation & Setup

1. **Clone the Repository**:
   ```bash
   git clone https://github.com/your-username/packsureai.git
   cd packsureai
   ```

2. **Install Dependencies**:
   ```bash
   flutter pub get
   ```

3. **(Optional) Configure USDA API Key**:
   To enable supplementary USDA FoodData Central lookup, build with the `USDA_API_KEY` dart-define flag:
   ```bash
   flutter run --dart-define=USDA_API_KEY=YOUR_USDA_API_KEY
   ```

4. **Run the Application**:
   ```bash
   flutter run
   ```

---

## 📱 Permissions Required

Defined in `android/app/src/main/AndroidManifest.xml`:
- `android.permission.CAMERA`: Required for label photo capture and barcode scanning.
- `android.permission.RECORD_AUDIO`: Required for live voice commands.
- `android.permission.INTERNET`: Required for product barcode API lookups.
- `android.permission.VIBRATE`: Required for haptic feedback upon detection.

---

## 📜 Prototype Disclaimer

This application is a prototype developed for **Smart India Hackathon (SIH) 2026**. It uses optical character recognition, open web product databases, and keyword screening for basic guidance. Database information can be incomplete or outdated. Missing allergen information in a database does not guarantee allergen-free food. Always verify product labels manually.
