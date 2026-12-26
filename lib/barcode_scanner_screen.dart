import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:vibration/vibration.dart';

import 'food_product_api_service.dart';

enum SafetyLevel { safe, caution, unsafe }

class SafetyEvaluation {
  final SafetyLevel level;
  final String badgeTitle;
  final String message;

  const SafetyEvaluation({
    required this.level,
    required this.badgeTitle,
    required this.message,
  });
}

class BarcodeScannerScreen extends StatefulWidget {
  final String language;
  final Future<void> Function(String) speak;
  final Map<String, String> userProfile;

  /// Single shared synonym map used by both OCR and barcode screening.
  static const Map<String, List<String>> allergenSynonyms = {
    'dairy': ['dairy', 'milk', 'butter', 'cheese', 'cream', 'whey', 'casein', 'lactose', 'ghee', 'curd', 'yogurt', 'paneer'],
    'milk': ['dairy', 'milk', 'butter', 'cheese', 'cream', 'whey', 'casein', 'lactose', 'ghee', 'curd', 'yogurt', 'paneer'],
    'lactose': ['dairy', 'milk', 'lactose', 'whey', 'cheese', 'cream', 'butter', 'curd', 'yogurt'],
    'peanut': ['peanut', 'peanuts', 'groundnut', 'groundnuts', 'arachis'],
    'peanuts': ['peanut', 'peanuts', 'groundnut', 'groundnuts', 'arachis'],
    'groundnut': ['peanut', 'peanuts', 'groundnut', 'groundnuts'],
    'gluten': ['gluten', 'wheat', 'barley', 'rye', 'oats', 'semolina', 'maida', 'atta', 'flour'],
    'wheat': ['gluten', 'wheat', 'semolina', 'maida', 'atta', 'flour'],
    'egg': ['egg', 'eggs', 'albumin', 'ovalbumin', 'yolk'],
    'eggs': ['egg', 'eggs', 'albumin', 'ovalbumin', 'yolk'],
    'soy': ['soy', 'soya', 'lecithin', 'tofu', 'edamame', 'soybean'],
    'soya': ['soy', 'soya', 'lecithin', 'tofu', 'edamame', 'soybean'],
    'nut': ['almond', 'walnut', 'cashew', 'pistachio', 'hazelnut', 'macadamia', 'pecan', 'tree nut', 'tree nuts', 'mixed nuts', 'nut'],
    'nuts': ['almond', 'walnut', 'cashew', 'pistachio', 'hazelnut', 'macadamia', 'pecan', 'tree nut', 'tree nuts', 'mixed nuts', 'nuts'],
    'tree nuts': ['almond', 'walnut', 'cashew', 'pistachio', 'hazelnut', 'macadamia', 'pecan', 'tree nut', 'tree nuts'],
    'cashew': ['cashew', 'cashews', 'kaju'],
    'cashews': ['cashew', 'cashews', 'kaju'],
    'almond': ['almond', 'almonds', 'badam'],
    'almonds': ['almond', 'almonds', 'badam'],
    'fish': ['fish', 'fishes', 'salmon', 'tuna', 'cod', 'anchovy', 'sardine'],
    'shellfish': ['shrimp', 'prawn', 'prawns', 'crab', 'lobster', 'clam', 'mussel', 'oyster', 'shellfish'],
    'sugar': ['sugar', 'sugars', 'sucrose', 'glucose', 'fructose', 'syrup', 'jaggery', 'caramel', 'sweetener', 'dextrose', 'maltose'],
    'salt': ['salt', 'sodium', 'salted', 'sea salt', 'rock salt', 'msg', 'monosodium'],
    'sodium': ['salt', 'sodium', 'salted', 'sea salt', 'rock salt', 'msg', 'monosodium'],
    'sesame': ['sesame', 'til'],
    'mustard': ['mustard', 'rai'],
  };

  /// Word-boundary matcher so "nut" won't match "nutrition" and "egg" won't match "veggie".
  static bool containsWholeTerm(String text, String term) {
    final trimmed = term.trim().toLowerCase();
    if (trimmed.isEmpty) return false;
    final escaped = RegExp.escape(trimmed);
    return RegExp('(?<![a-z])$escaped(?![a-z])').hasMatch(text);
  }

  static bool matchesAnyTerm(String text, List<String> terms) {
    for (final term in terms) {
      if (containsWholeTerm(text, term)) return true;
    }
    return false;
  }

  static List<String> cleanAllergyTokens(String raw) {
    if (raw.trim().isEmpty) return [];

    final rawTokens = raw.toLowerCase().split(RegExp(r'[,;]'));
    final cleaned = <String>[];
    final noiseWords = RegExp(
      r'\b(allergy|allergies|intolerance|sensitivity|sensitive|problem|issues|issue|free|diet|disease|type\s*\d*)\b',
    );

    for (var token in rawTokens) {
      token = token.replaceAll(noiseWords, '').trim();
      if (token.isEmpty) continue;

      cleaned.add(token);
      if (token.endsWith('ies') && token.length > 4) {
        cleaned.add('${token.substring(0, token.length - 3)}y');
      } else if (token.endsWith('es') && token.length > 3) {
        cleaned.add(token.substring(0, token.length - 2));
      } else if (token.endsWith('s') && !token.endsWith('ss') && token.length > 3) {
        cleaned.add(token.substring(0, token.length - 1));
      }
    }

    return cleaned.toSet().toList();
  }

  /// Extracts a numeric value (e.g. "210 mg/dL" -> 210.0).
  static double? parseMetricNumber(String raw) {
    final match = RegExp(r'\d+(?:\.\d+)?').firstMatch(raw.trim());
    if (match == null) return null;
    return double.tryParse(match.group(0)!);
  }

  /// Parses blood pressure formatted as "120/80" (systolic/diastolic).
  static ({int systolic, int diastolic})? parseBloodPressure(String raw) {
    final match = RegExp(r'(\d{2,3})\s*/\s*(\d{2,3})').firstMatch(raw.trim());
    if (match == null) return null;
    final sys = int.tryParse(match.group(1)!);
    final dia = int.tryParse(match.group(2)!);
    if (sys == null || dia == null) return null;
    return (systolic: sys, diastolic: dia);
  }

  static String bloodPressureStatus(String raw) {
    final lower = raw.toLowerCase().trim();
    if (lower.isEmpty || lower == 'no' || lower == 'none' || lower == 'ok') return '';
    final parsed = parseBloodPressure(raw);
    if (parsed != null) {
      if (parsed.systolic >= 130 || parsed.diastolic >= 80) return 'High';
      if (parsed.systolic >= 120 && parsed.diastolic < 80) return 'Elevated';
      return 'Normal';
    }
    final single = parseMetricNumber(raw);
    if (single != null) {
      if (single >= 130) return 'High';
      if (single >= 120) return 'Elevated';
      return 'Normal';
    }
    if (lower.contains('high') || lower.contains('hyper')) return 'High';
    if (lower.contains('normal') || lower.contains('low')) return 'Normal';
    return '';
  }

  static bool isHighBloodPressure(String raw) => bloodPressureStatus(raw) == 'High';

  static String cholesterolStatus(String raw) {
    final lower = raw.toLowerCase().trim();
    if (lower.isEmpty || lower == 'no' || lower == 'none' || lower == 'ok') return '';
    final val = parseMetricNumber(raw);
    if (val != null) {
      if (val >= 240) return 'High';
      if (val >= 200) return 'Borderline High';
      return 'Normal';
    }
    if (lower.contains('high')) return 'High';
    if (lower.contains('normal')) return 'Normal';
    return '';
  }

  static bool isHighCholesterol(String raw) {
    final status = cholesterolStatus(raw);
    return status == 'High' || status == 'Borderline High';
  }

  static String bloodSugarStatus(String raw) {
    final lower = raw.toLowerCase().trim();
    if (lower.isEmpty || lower == 'no' || lower == 'none' || lower == 'ok') return '';
    final val = parseMetricNumber(raw);
    if (val != null) {
      if (val >= 126) return 'High / Diabetic';
      if (val >= 100) return 'Elevated';
      return 'Normal';
    }
    if (lower.contains('high') || lower.contains('diabet')) return 'High / Diabetic';
    if (lower.contains('normal')) return 'Normal';
    return '';
  }

  static bool isHighBloodSugar(String raw) => bloodSugarStatus(raw) == 'High / Diabetic';

  /// Picks the best installed STT locale matching English, Hindi, or Bengali.
  static Future<String> resolveSpeechLocale(
    stt.SpeechToText speech,
    String language,
  ) async {
    final targetPrefix = language == 'Bengali'
        ? 'bn'
        : language == 'Hindi'
            ? 'hi'
            : 'en';
    final preferred = language == 'Bengali'
        ? ['bn_IN', 'bn-IN', 'bn_BD', 'bn-BD']
        : language == 'Hindi'
            ? ['hi_IN', 'hi-IN']
            : ['en_IN', 'en-IN', 'en_US', 'en-US', 'en_GB', 'en-GB'];

    try {
      final available = await speech.locales();
      if (available.isNotEmpty) {
        for (final pref in preferred) {
          final normPref = pref.replaceAll('-', '_').toLowerCase();
          for (final loc in available) {
            if (loc.localeId.replaceAll('-', '_').toLowerCase() == normPref) {
              return loc.localeId;
            }
          }
        }
        for (final loc in available) {
          if (loc.localeId.toLowerCase().startsWith(targetPrefix)) {
            return loc.localeId;
          }
        }
      }
      final sys = await speech.systemLocale();
      if (sys != null && sys.localeId.isNotEmpty) {
        return sys.localeId;
      }
    } catch (_) {}

    return language == 'Bengali'
        ? 'bn-IN'
        : language == 'Hindi'
            ? 'hi-IN'
            : 'en-US';
  }

  /// Checks if recognized speech contains any keyword (English, Hindi, or Bengali).
  static bool matchesAnyPhrase(String text, List<String> keywords) {
    final lower = text.toLowerCase().trim();
    for (final k in keywords) {
      if (lower.contains(k.toLowerCase())) return true;
    }
    return false;
  }

  const BarcodeScannerScreen({
    super.key,
    required this.language,
    required this.speak,
    required this.userProfile,
  });

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen>
    with WidgetsBindingObserver {
  static const String _usdaApiKey = String.fromEnvironment('USDA_API_KEY');

  final MobileScannerController _controller = MobileScannerController();
  final stt.SpeechToText _speech = stt.SpeechToText();

  bool _scanned = false;
  bool _loading = false;
  bool _torchOn = false;
  bool _speechReady = false;
  bool _isListening = false;
  bool _isSpeaking = false;
  bool _restartScheduled = false;
  bool _handledThisListen = false;
  String _pendingWords = '';
  String _speechLocale = 'en-US';
  Timer? _ttsWatchdog;
  Timer? _guidanceTimer;
  int _guidanceIndex = 0;

  static const List<String> _notDetectedPrompts = [
    'Barcode not detected. Move the camera slightly.',
    'Still looking for the barcode. Flip the product or move a little closer.',
    'No barcode in view. Check the back or side of the package.',
  ];

  String? _barcode;
  String? _error;
  Map<String, dynamic>? _product;
  String _statusMessage = 'Center the food barcode inside the frame.';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initSpeech();
    _startGuidanceTimer();
    Future.delayed(const Duration(milliseconds: 500), () async {
      if (!mounted) return;
      await _speakSafely(
        'Barcode scanner active. Hold your phone steady and center the barcode inside the frame.',
      );
    });
  }

  void _startGuidanceTimer() {
    _guidanceTimer?.cancel();
    _guidanceTimer = Timer.periodic(const Duration(milliseconds: 5200), (_) {
      if (!mounted || _scanned || _loading || _isSpeaking) return;
      final prompt =
          _notDetectedPrompts[_guidanceIndex % _notDetectedPrompts.length];
      _guidanceIndex++;
      setState(() => _statusMessage = prompt);
      _speakSafely(prompt);
    });
  }

  Future<void> _speakSafely(String message) async {
    if (!mounted) return;
    _isSpeaking = true;
    _ttsWatchdog?.cancel();
    _ttsWatchdog = Timer(const Duration(seconds: 12), () {
      _isSpeaking = false;
      if (mounted && !_scanned && _speechReady) {
        _scheduleListeningRestart(delayMs: 400);
      }
    });
    if (_speech.isListening) {
      await _speech.stop();
      if (mounted) setState(() => _isListening = false);
    }
    try {
      await widget.speak(message);
    } finally {
      _ttsWatchdog?.cancel();
      _isSpeaking = false;
      if (mounted && !_scanned && _speechReady) {
        _scheduleListeningRestart(delayMs: 900);
      }
    }
  }

  void _scheduleListeningRestart({int delayMs = 600}) {
    if (_restartScheduled || !mounted || _scanned || _isSpeaking || !_speechReady) {
      return;
    }
    _restartScheduled = true;
    Future.delayed(Duration(milliseconds: delayMs), () {
      _restartScheduled = false;
      if (mounted && !_scanned && !_isSpeaking) {
        _startContinuousListening();
      }
    });
  }

  Future<void> _initSpeech() async {
    try {
      final ok = await _speech.initialize(
        onError: (e) {
          if (mounted) {
            setState(() => _isListening = false);
          }
          if (e.errorMsg != 'error_permission') {
            _scheduleListeningRestart(delayMs: 1000);
          }
        },
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'listening') {
            setState(() => _isListening = true);
          } else if (status == 'done' || status == 'notListening') {
            setState(() => _isListening = false);
            if (!_handledThisListen && _pendingWords.trim().isNotEmpty && !_scanned) {
              final text = _pendingWords.trim();
              _pendingWords = '';
              _handledThisListen = true;
              _handleVoiceCommand(text.toLowerCase());
            }
            if (!_scanned && !_isSpeaking) {
              _scheduleListeningRestart(delayMs: 500);
            }
          }
        },
      );
      if (ok) {
        _speechLocale = await BarcodeScannerScreen.resolveSpeechLocale(
          _speech,
          widget.language,
        );
      }
      if (mounted) {
        setState(() => _speechReady = ok);
        if (ok && !_isSpeaking) {
          _startContinuousListening();
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _speechReady = false;
          _isListening = false;
        });
      }
    }
  }

  Future<void> _startContinuousListening() async {
    if (!_speechReady || !mounted || _scanned || _isSpeaking) return;
    if (_speech.isListening) return;

    _pendingWords = '';
    _handledThisListen = false;

    try {
      await _speech.listen(
        onResult: (result) async {
          final words = result.recognizedWords.trim();
          if (words.isNotEmpty) {
            _pendingWords = words;
          }
          if (result.finalResult && !_handledThisListen && words.isNotEmpty) {
            _handledThisListen = true;
            _pendingWords = '';
            await _handleVoiceCommand(words.toLowerCase());
            if (mounted && !_scanned && !_isSpeaking) {
              _scheduleListeningRestart(delayMs: 500);
            }
          }
        },
        listenOptions: stt.SpeechListenOptions(
          listenFor: const Duration(seconds: 20),
          pauseFor: const Duration(seconds: 2),
          partialResults: true,
          cancelOnError: false,
          listenMode: stt.ListenMode.confirmation,
          localeId: _speechLocale,
        ),
      );
      if (mounted) setState(() => _isListening = true);
    } catch (_) {
      if (mounted) setState(() => _isListening = false);
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
      if (mounted) setState(() => _torchOn = !_torchOn);
      await _speakSafely(_torchOn ? 'Flashlight turned on.' : 'Flashlight turned off.');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Flashlight is not available on this device.')),
      );
      await _speakSafely('Flashlight is not available on this device.');
    }
  }

  Future<void> _handleVoiceCommand(String c) async {
    if (BarcodeScannerScreen.matchesAnyPhrase(c, const [
      'scan again', 'scan', 'restart', 'dobara', 'स्कैन', 'दोबारा', 'স্ক্যান', 'আবার স্ক্যান',
    ])) {
      await _scanAgain();
    } else if (BarcodeScannerScreen.matchesAnyPhrase(c, const [
      'repeat', 'again', 'read', 'phir se', 'dobara', 'दोहरा', 'फिर से', 'रिपीट', 'पढ़', 'आवाज', 'আবার', 'পড়ো', 'পড়', 'বলো', 'রিপিট',
    ])) {
      if (_product != null) {
        await _speakSafely(_speechSummary(_product!));
      } else if (_error != null) {
        await _speakSafely(_error!);
      } else {
        await _speakSafely('No product scanned yet. Center the barcode inside the frame.');
      }
    } else if (BarcodeScannerScreen.matchesAnyPhrase(c, const [
      'flashlight', 'torch', 'light', 'roshni', 'batti', 'लाइट', 'टॉर्च', 'फ्लैश', 'रोशनी', 'बत्ती', 'লাইট', 'টর্চ', 'ফ্ল্যাশ', 'আলো',
    ])) {
      await _toggleTorch();
    } else if (BarcodeScannerScreen.matchesAnyPhrase(c, const [
      'back', 'close', 'exit', 'wapas', 'band', 'वापस', 'पीछे', 'बंद', 'পিছনে', 'ফিরে', 'ব্যাক', 'বন্ধ',
    ])) {
      await _speech.stop();
      if (mounted) Navigator.pop(context);
    } else if (BarcodeScannerScreen.matchesAnyPhrase(c, const [
      'help', 'madad', 'sahayata', 'मदद', 'हेल्प', 'সাহায্য', 'হেল্প',
    ])) {
      await _speakSafely(
        'Say flashlight, repeat, scan again, or back.',
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _guidanceTimer?.cancel();
      _controller.stop();
      _speech.stop();
      if (mounted) setState(() => _isListening = false);
    } else if (state == AppLifecycleState.resumed && mounted && !_scanned) {
      _controller.start();
      _startGuidanceTimer();
      _scheduleListeningRestart(delayMs: 500);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _guidanceTimer?.cancel();
    _ttsWatchdog?.cancel();
    _speech.stop();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_scanned || _loading) return;

    String? code;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue?.trim();
      if (value != null && value.isNotEmpty) {
        code = value;
        break;
      }
    }
    if (code == null) return;

    _guidanceTimer?.cancel();
    setState(() {
      _scanned = true;
      _loading = true;
      _barcode = code;
      _product = null;
      _error = null;
      _isListening = false;
      _statusMessage = 'Barcode detected: $code. Looking up product...';
    });

    await _speech.stop();

    try {
      if (await Vibration.hasVibrator()) {
        await Vibration.vibrate(duration: 180);
      }
    } catch (e) {
      debugPrint('Vibration failed: $e');
    }

    if (!mounted) return;
    await _speakSafely('Barcode detected. Looking up product information.');
    if (!mounted) return;
    await _controller.stop();
    await _lookup(code);
  }

  Future<void> _lookup(String code) async {
    final foundProduct = await FoodProductApiService.lookupBarcode(
      code,
      language: widget.language,
      usdaApiKey: _usdaApiKey,
    );

    if (!mounted) return;

    if (foundProduct != null) {
      setState(() {
        _product = foundProduct;
        _error = null;
        _loading = false;
        _statusMessage = 'Product found: ${_name(foundProduct)}';
      });
      await _speakSafely(_speechSummary(foundProduct));
      return;
    }

    final notFound =
        'Barcode $code was not found in the available databases. Try scanning the printed product label instead.';
    setState(() {
      _error = notFound;
      _loading = false;
      _statusMessage = 'Product not found in databases.';
    });

    await _speakSafely(
      'This product was not found in the available databases. Please use the label scanner to read the package.',
    );
  }

  String _text(dynamic value) {
    if (value == null) return '';
    return value.toString().trim();
  }

  String _name(Map<String, dynamic> product) {
    final n = _text(product['product_name'] ?? product['product_name_en']);
    return n.isEmpty ? 'Unnamed Product' : n;
  }

  String _ingredients(Map<String, dynamic> product) {
    if (widget.language == 'English') {
      return _text(product['ingredients_text_en'] ?? product['ingredients_text']);
    }
    return _text(product['ingredients_text']);
  }

  String _allergens(Map<String, dynamic> product) {
    if (widget.language == 'English') {
      return _text(product['allergens_en'] ?? product['allergens']);
    }
    return _text(product['allergens']);
  }

  double? _extractNutrient(Map<String, dynamic> product, List<String> keys) {
    final nutriments = product['nutriments'];
    if (nutriments is Map) {
      for (final key in keys) {
        final variants = ['${key}_100g', '${key}_value', '${key}_serving', key];
        for (final vKey in variants) {
          final val = nutriments[vKey];
          if (val != null) {
            final parsed = double.tryParse(val.toString().replaceAll(RegExp(r'[^\d.]'), ''));
            if (parsed != null) return parsed;
          }
        }
      }
    }

    final usda = product['usda_nutrition'];
    if (usda is Map && usda['nutrients'] is Map) {
      final nutrients = usda['nutrients'] as Map;
      for (final key in keys) {
        for (final entry in nutrients.entries) {
          final entryKey = entry.key.toString().toLowerCase();
          if (entryKey.contains(key.toLowerCase())) {
            final valStr = entry.value.toString().toLowerCase();
            final parsed = double.tryParse(valStr.replaceAll(RegExp(r'[^\d.]'), ''));
            if (parsed != null) {
              if (valStr.contains('mg') && key.contains('sodium')) {
                return parsed / 1000.0;
              }
              return parsed;
            }
          }
        }
      }
    }

    return null;
  }

  String _quantity(Map<String, dynamic> product) {
    final q = _text(product['quantity']);
    if (q.isNotEmpty) return q;

    final pq = _text(product['product_quantity']);
    final pqu = _text(product['product_quantity_unit']);
    if (pq.isNotEmpty) return '$pq $pqu'.trim();

    final ss = _text(product['serving_size']);
    if (ss.isNotEmpty) return ss;

    return '';
  }

  String _getAllScannedProductText(Map<String, dynamic> product) {
    final buffer = StringBuffer();
    void add(dynamic val) {
      if (val == null) return;
      if (val is String && val.trim().isNotEmpty) {
        buffer.write(' ');
        buffer.write(val.trim());
      } else if (val is List) {
        buffer.write(' ');
        buffer.write(val.join(' '));
      } else if (val is Map) {
        val.forEach((_, v) => add(v));
      }
    }

    add(product['product_name']);
    add(product['product_name_en']);
    add(product['brands']);
    add(product['ingredients_text']);
    add(product['ingredients_text_en']);
    add(product['ingredients_tags']);
    add(product['allergens']);
    add(product['allergens_en']);
    add(product['allergens_tags']);
    add(product['categories']);
    add(product['description']);
    add(product['food_groups']);
    add(product['usda_nutrition']);

    return buffer.toString().toLowerCase();
  }

  SafetyEvaluation _evaluateFoodForUser(Map<String, dynamic> product) {
    final name = widget.userProfile['name']?.trim() ?? '';
    final allergiesStr = widget.userProfile['allergies']?.trim() ?? '';
    final bp = widget.userProfile['bloodPressure']?.toLowerCase().trim() ?? '';
    final cholesterolStr = widget.userProfile['cholesterol']?.toLowerCase().trim() ?? '';
    final sugarLevel = widget.userProfile['sugarLevel']?.toLowerCase().trim() ?? '';
    final diet = widget.userProfile['diet']?.toLowerCase().trim() ?? '';

    final fullText = _getAllScannedProductText(product);
    final allergyTokens = BarcodeScannerScreen.cleanAllergyTokens(allergiesStr);

    final detectedAllergies = <String>{};
    for (final allergy in allergyTokens) {
      final terms = BarcodeScannerScreen.allergenSynonyms[allergy] ?? [allergy];
      if (BarcodeScannerScreen.matchesAnyTerm(fullText, terms)) {
        detectedAllergies.add(allergy);
      }
    }

    final sugars = _extractNutrient(product, ['sugars', 'sugar']);
    final sodium = _extractNutrient(product, ['sodium']);
    final salt = _extractNutrient(product, ['salt']);
    final satFat = _extractNutrient(product, ['saturated-fat', 'sat-fat']);

    final prefix = name.isNotEmpty ? '$name, t' : 'T';

    // 1. Direct allergy match -> UNSAFE
    if (detectedAllergies.isNotEmpty) {
      final allergyText = detectedAllergies.join(', ');
      return SafetyEvaluation(
        level: SafetyLevel.unsafe,
        badgeTitle: 'NOT SAFE FOR YOU',
        message:
            '${prefix}his product contains $allergyText, which matches your allergy profile. Do not consume this.',
      );
    }

    // 2. Medical condition & dietary conflicts -> UNSAFE
    final healthReasons = <String>[];
    final healthConditions = <String>[];

    if (BarcodeScannerScreen.isHighBloodPressure(bp)) {
      final isHighSodium = (sodium != null && sodium > 0.3) ||
          (salt != null && salt > 0.75) ||
          BarcodeScannerScreen.matchesAnyTerm(fullText, const ['salt', 'sodium', 'salted', 'msg']);
      if (isHighSodium) {
        healthReasons.add('high sodium content');
        healthConditions.add('high blood pressure');
      }
    }

    if (BarcodeScannerScreen.isHighCholesterol(cholesterolStr)) {
      final isHighSatFat = (satFat != null && satFat > 3.0) ||
          BarcodeScannerScreen.matchesAnyTerm(fullText, const [
            'saturated fat',
            'palm oil',
            'butter',
            'ghee',
            'lard',
            'trans fat',
            'hydrogenated',
            'margarine',
          ]);
      if (isHighSatFat) {
        healthReasons.add('high saturated fat');
        healthConditions.add('high cholesterol');
      }
    }

    if (BarcodeScannerScreen.isHighBloodSugar(sugarLevel)) {
      final isHighSugar = (sugars != null && sugars > 5.0) ||
          BarcodeScannerScreen.matchesAnyTerm(fullText, const [
            'sugar',
            'syrup',
            'glucose',
            'sucrose',
            'fructose',
            'sweetener',
            'dextrose',
            'jaggery',
            'maltose',
          ]);
      if (isHighSugar) {
        healthReasons.add('high sugar content');
        healthConditions.add('diabetes / high sugar');
      }
    }

    if (diet.contains('vegan')) {
      const nonVegan = [
        'milk', 'dairy', 'butter', 'cheese', 'whey', 'egg', 'eggs',
        'meat', 'chicken', 'fish', 'gelatin', 'gelatine', 'honey',
      ];
      final found = nonVegan
          .where((item) => BarcodeScannerScreen.containsWholeTerm(fullText, item))
          .toList();
      if (found.isNotEmpty) {
        healthReasons.add('non-vegan ingredients (${found.take(2).join(', ')})');
        healthConditions.add('a vegan diet');
      }
    } else if (diet.contains('veg') && !diet.contains('non')) {
      const nonVeg = [
        'meat', 'chicken', 'pork', 'beef', 'bacon', 'fish', 'gelatin', 'gelatine', 'carmine',
      ];
      final found = nonVeg
          .where((item) => BarcodeScannerScreen.containsWholeTerm(fullText, item))
          .toList();
      if (found.isNotEmpty) {
        healthReasons.add('non-vegetarian ingredients (${found.take(2).join(', ')})');
        healthConditions.add('a vegetarian diet');
      }
    }

    if (healthReasons.isNotEmpty) {
      return SafetyEvaluation(
        level: SafetyLevel.unsafe,
        badgeTitle: 'NOT SAFE FOR YOU',
        message:
            '${prefix}his product is flagged for ${healthReasons.join(' and ')} based on your ${healthConditions.join(' and ')}.',
      );
    }

    // 3. Moderate nutritional warnings -> CAUTION
    final healthWarnings = <String>[];
    if (sugars != null && sugars > 12.0) {
      healthWarnings.add('high sugar (${sugars.toStringAsFixed(1)} g / 100 g)');
    }
    if (sodium != null && sodium > 0.5) {
      healthWarnings.add('high sodium (${sodium.toStringAsFixed(2)} g / 100 g)');
    } else if (salt != null && salt > 1.2) {
      healthWarnings.add('high salt (${salt.toStringAsFixed(2)} g / 100 g)');
    }
    if (satFat != null && satFat > 4.0) {
      healthWarnings.add('high saturated fat (${satFat.toStringAsFixed(1)} g / 100 g)');
    }

    if (healthWarnings.isNotEmpty) {
      return SafetyEvaluation(
        level: SafetyLevel.caution,
        badgeTitle: 'TRY TO AVOID',
        message:
            '${prefix}his product contains ${healthWarnings.join(' and ')}. Consume sparingly.',
      );
    }

    // 4. Safe
    return SafetyEvaluation(
      level: SafetyLevel.safe,
      badgeTitle: 'LOOKS SAFE FOR YOU',
      message:
          '${prefix}his product shows no conflicts with your saved profile. Always double-check the package label.',
    );
  }

  String _speechSummary(Map<String, dynamic> product) {
    final productName = _name(product);
    final qty = _quantity(product);
    final evaluation = _evaluateFoodForUser(product);
    final qtyPart = qty.isEmpty ? '' : 'Quantity: $qty. ';
    return 'Product name: $productName. $qtyPart${evaluation.badgeTitle}. ${evaluation.message}';
  }

  Future<void> _scanAgain() async {
    if (!mounted || _loading) return;

    setState(() {
      _scanned = false;
      _barcode = null;
      _product = null;
      _error = null;
      _torchOn = false;
      _statusMessage = 'Center the food barcode inside the frame.';
    });

    await _speakSafely('Camera restarted. Center the barcode inside the frame.');
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;

    try {
      await _controller.start();
      _startGuidanceTimer();
      _scheduleListeningRestart(delayMs: 300);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _scanned = true;
        _error = 'Could not restart the camera. Close the scanner and open it again.';
        _statusMessage = _error!;
      });
      await _speakSafely(_error!);
    }
  }

  Widget _buildSafetyCard(SafetyEvaluation eval) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final Color bg;
    final Color border;
    final Color fg;
    final IconData icon;

    switch (eval.level) {
      case SafetyLevel.unsafe:
        bg = isDark ? const Color(0xFF3E1618) : const Color(0xFFFDECEC);
        border = isDark ? const Color(0xFFEF5350) : const Color(0xFFD32F2F);
        fg = isDark ? const Color(0xFFFFCDD2) : const Color(0xFF8E1414);
        icon = Icons.dangerous_rounded;
        break;
      case SafetyLevel.caution:
        bg = isDark ? const Color(0xFF3B2D0E) : const Color(0xFFFFF8E1);
        border = isDark ? const Color(0xFFFFB300) : const Color(0xFFD97706);
        fg = isDark ? const Color(0xFFFFE082) : const Color(0xFF92400E);
        icon = Icons.warning_amber_rounded;
        break;
      case SafetyLevel.safe:
        bg = isDark ? const Color(0xFF133322) : const Color(0xFFEAF7EE);
        border = isDark ? const Color(0xFF66BB6A) : const Color(0xFF2E7D32);
        fg = isDark ? const Color(0xFFC8E6C9) : const Color(0xFF14532D);
        icon = Icons.verified_rounded;
        break;
    }

    return Semantics(
      liveRegion: true,
      label: '${eval.badgeTitle}. ${eval.message}',
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border, width: 1.6),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: border.withOpacity(0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: border, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    eval.badgeTitle,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: fg,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    eval.message,
                    style: TextStyle(
                      fontSize: 14.5,
                      color: fg,
                      height: 1.38,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNutriScoreBadge(String? rawGrade) {
    final grade = _text(rawGrade).toUpperCase();
    if (!['A', 'B', 'C', 'D', 'E'].contains(grade)) return const SizedBox.shrink();

    const colors = {
      'A': Color(0xFF038141),
      'B': Color(0xFF85BB2F),
      'C': Color(0xFFFECB02),
      'D': Color(0xFFEE8100),
      'E': Color(0xFFE63E11),
    };
    final color = colors[grade]!;
    final textColor = grade == 'C' ? Colors.black87 : Colors.white;

    return Semantics(
      label: 'Nutri-Score grade $grade',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'NUTRI-SCORE ',
              style: TextStyle(
                color: textColor.withOpacity(0.9),
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
            Text(
              grade,
              style: TextStyle(
                color: textColor,
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNutritionCard(Map<String, dynamic> product) {
    final raw = product['nutriments'];
    if (raw is! Map) return const SizedBox.shrink();

    final n = Map<String, dynamic>.from(raw);
    final rows = <_NutrientRow>[];

    void add(String key, String label, String unit, {double? highThreshold}) {
      final val = n['${key}_100g'];
      if (val == null) return;
      final parsed = double.tryParse(val.toString());
      final display = parsed != null
          ? '${parsed % 1 == 0 ? parsed.toInt() : parsed.toStringAsFixed(1)} $unit'
          : '$val $unit';
      final isHigh = highThreshold != null && parsed != null && parsed > highThreshold;
      rows.add(_NutrientRow(label: label, value: display, isHigh: isHigh));
    }

    add('energy-kcal', 'Energy', 'kcal');
    add('fat', 'Fat', 'g', highThreshold: 17.5);
    add('saturated-fat', 'Saturated fat', 'g', highThreshold: 4.0);
    add('carbohydrates', 'Carbohydrates', 'g');
    add('sugars', 'Sugars', 'g', highThreshold: 12.0);
    add('proteins', 'Protein', 'g');
    add('salt', 'Salt', 'g', highThreshold: 1.2);

    if (rows.isEmpty) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.analytics_outlined, color: scheme.primary, size: 22),
                const SizedBox(width: 8),
                Text(
                  'Nutrition per 100 g',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...rows.asMap().entries.map((entry) {
              final i = entry.key;
              final row = entry.value;
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                decoration: BoxDecoration(
                  color: i.isEven
                      ? scheme.surfaceContainerHighest.withOpacity(0.35)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        row.label,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                      ),
                    ),
                    if (row.isHigh) ...[
                      Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade100,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'HIGH',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.amber.shade900,
                          ),
                        ),
                      ),
                    ],
                    Text(
                      row.value,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard(String title, String value, IconData icon) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(
              value,
              style: const TextStyle(fontSize: 15, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUsdaCard(Map<String, dynamic> data) {
    final nutrients = data['nutrients'];
    if (nutrients is! Map || nutrients.isEmpty) return const SizedBox.shrink();
    final lines = <String>[
      if (_text(data['description']).isNotEmpty) 'Food: ${_text(data['description'])}',
      if (_text(data['brandOwner']).isNotEmpty) 'Brand: ${_text(data['brandOwner'])}',
      ...nutrients.entries.map((e) => '${e.key}: ${e.value}'),
    ];
    return _buildInfoCard('USDA Supplementary Nutrition', lines.join('\n'), Icons.science_outlined);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final product = _product;
    final imageUrl = product?['image_front_url']?.toString();
    final evaluation = product != null ? _evaluateFoodForUser(product) : null;
    final profileName = (widget.userProfile['name']?.trim().isNotEmpty == true)
        ? widget.userProfile['name']!.trim()
        : (widget.userProfile['relation']?.trim().isNotEmpty == true
            ? widget.userProfile['relation']!.trim()
            : '');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Barcode Scanner'),
        actions: [
          if (profileName.isNotEmpty)
            Center(
              child: Container(
                margin: const EdgeInsets.only(right: 4),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withOpacity(0.75),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'For: $profileName',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          IconButton(
            tooltip: _torchOn ? 'Turn flashlight off' : 'Turn flashlight on',
            onPressed: _toggleTorch,
            icon: Icon(_torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            // Voice status banner
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withOpacity(0.55),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: scheme.primary.withOpacity(0.2)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _isListening ? Icons.mic_rounded : Icons.record_voice_over_rounded,
                      color: scheme.onPrimary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              _isListening ? 'Listening for voice commands' : 'Voice-Guided Mode',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: scheme.onPrimaryContainer,
                              ),
                            ),
                            if (_isListening) ...[
                              const SizedBox(width: 6),
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: Colors.red.shade600,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _statusMessage,
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onPrimaryContainer.withOpacity(0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Viewfinder
            if (!_scanned) ...[
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: SizedBox(
                  height: 300,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      MobileScanner(
                        controller: _controller,
                        onDetect: _onDetect,
                      ),
                      const IgnorePointer(
                        child: CustomPaint(painter: _ScannerReticlePainter()),
                      ),
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 14,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.65),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Text(
                              'Align barcode inside the corners',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _CommandChip(label: '"Flashlight"'),
                  _CommandChip(label: '"Repeat"'),
                  _CommandChip(label: '"Help"'),
                  _CommandChip(label: '"Back"'),
                ],
              ),
            ],

            // Loading state
            if (_loading) ...[
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                  child: Column(
                    children: [
                      const CircularProgressIndicator(
                        semanticsLabel: 'Looking up product information',
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Searching food databases...',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      if (_barcode != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Barcode: $_barcode',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],

            // Error state
            if (_error != null && !_loading) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: scheme.errorContainer.withOpacity(0.65),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: scheme.error.withOpacity(0.35)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.search_off_rounded, color: scheme.error, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Product Not Found',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              color: scheme.onErrorContainer,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _error!,
                            style: TextStyle(color: scheme.onErrorContainer, height: 1.35),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Found product
            if (product != null && evaluation != null) ...[
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (imageUrl != null && imageUrl.startsWith('https://')) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.network(
                            imageUrl,
                            width: 84,
                            height: 84,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              width: 84,
                              height: 84,
                              color: scheme.surfaceContainerHighest,
                              child: Icon(Icons.fastfood_rounded, color: scheme.onSurfaceVariant),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _name(product),
                              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    height: 1.2,
                                  ),
                            ),
                            if (_text(product['brands']).isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                _text(product['brands']),
                                style: TextStyle(
                                  fontSize: 14.5,
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                _buildNutriScoreBadge(product['nutrition_grades']?.toString()),
                                if (_quantity(product).isNotEmpty)
                                  Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(_quantity(product)),
                                  ),
                                if (_barcode != null)
                                  Chip(
                                    visualDensity: VisualDensity.compact,
                                    avatar: const Icon(Icons.qr_code, size: 15),
                                    label: Text(_barcode!),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _buildSafetyCard(evaluation),
              const SizedBox(height: 12),
              _buildNutritionCard(product),
              if (_ingredients(product).isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildInfoCard('Ingredients', _ingredients(product), Icons.list_alt_rounded),
              ],
              if (_allergens(product).isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildInfoCard('Declared Allergens', _allergens(product), Icons.health_and_safety_outlined),
              ],
              if (_text(product['description']).isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildInfoCard('Description', _text(product['description']), Icons.description_outlined),
              ],
              if (_text(product['manufacturer']).isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildInfoCard('Manufacturer', _text(product['manufacturer']), Icons.factory_outlined),
              ],
              if (product['usda_nutrition'] is Map) ...[
                const SizedBox(height: 8),
                _buildUsdaCard(Map<String, dynamic>.from(product['usda_nutrition'] as Map)),
              ],
              if (_text(product['data_source']).isNotEmpty) ...[
                const SizedBox(height: 10),
                Center(
                  child: Text(
                    'Source: ${_text(product['data_source'])}',
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withOpacity(0.5),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, size: 18, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Database information can be incomplete or outdated. Missing allergen data does not guarantee a product is allergen-free. Always check the package label.',
                        style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Semantics(
                button: true,
                label: 'Read product information aloud',
                child: FilledButton.icon(
                  onPressed: () => _speakSafely(_speechSummary(product)),
                  icon: const Icon(Icons.volume_up_rounded),
                  label: const Text('Read Product Aloud'),
                ),
              ),
            ],

            if (_scanned && !_loading) ...[
              const SizedBox(height: 10),
              Semantics(
                button: true,
                label: 'Scan another product',
                child: OutlinedButton.icon(
                  onPressed: _scanAgain,
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('Scan Another Product'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NutrientRow {
  final String label;
  final String value;
  final bool isHigh;
  const _NutrientRow({required this.label, required this.value, required this.isHigh});
}

class _CommandChip extends StatelessWidget {
  final String label;
  const _CommandChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withOpacity(0.6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant),
      ),
    );
  }
}

class _ScannerReticlePainter extends CustomPainter {
  const _ScannerReticlePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2 - 10),
      width: size.width * 0.72,
      height: size.height * 0.56,
    );

    final overlayPaint = Paint()..color = Colors.black.withOpacity(0.32);
    final outer = Path()..addRect(Offset.zero & size);
    final inner = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(16)));
    canvas.drawPath(Path.combine(PathOperation.difference, outer, inner), overlayPaint);

    final cornerPaint = Paint()
      ..color = const Color(0xFF4DD0E1)
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const len = 26.0;
    const r = 16.0;
    final path = Path()
      // Top-left
      ..moveTo(rect.left, rect.top + len)
      ..lineTo(rect.left, rect.top + r)
      ..quadraticBezierTo(rect.left, rect.top, rect.left + r, rect.top)
      ..lineTo(rect.left + len, rect.top)
      // Top-right
      ..moveTo(rect.right - len, rect.top)
      ..lineTo(rect.right - r, rect.top)
      ..quadraticBezierTo(rect.right, rect.top, rect.right, rect.top + r)
      ..lineTo(rect.right, rect.top + len)
      // Bottom-left
      ..moveTo(rect.left, rect.bottom - len)
      ..lineTo(rect.left, rect.bottom - r)
      ..quadraticBezierTo(rect.left, rect.bottom, rect.left + r, rect.bottom)
      ..lineTo(rect.left + len, rect.bottom)
      // Bottom-right
      ..moveTo(rect.right - len, rect.bottom)
      ..lineTo(rect.right - r, rect.bottom)
      ..quadraticBezierTo(rect.right, rect.bottom, rect.right, rect.bottom - r)
      ..lineTo(rect.right, rect.bottom - len);

    canvas.drawPath(path, cornerPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
