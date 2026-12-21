import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:vibration/vibration.dart';

import 'food_product_api_service.dart';

class BarcodeScannerScreen extends StatefulWidget {
  final String language;
  final Future<void> Function(String) speak;
  final Map<String, String> userProfile;

  static final Map<String, List<String>> allergenSynonyms = {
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
    'nut': ['almond', 'walnut', 'cashew', 'pistachio', 'hazelnut', 'macadamia', 'pecan', 'nut', 'nuts'],
    'nuts': ['almond', 'walnut', 'cashew', 'pistachio', 'hazelnut', 'macadamia', 'pecan', 'nut', 'nuts'],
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

  const BarcodeScannerScreen({
    super.key,
    required this.language,
    required this.speak,
    required this.userProfile,
  });

  @override
  State<BarcodeScannerScreen> createState() =>
      _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen>
    with WidgetsBindingObserver {
  static const String _usdaApiKey =
  String.fromEnvironment('USDA_API_KEY');

  final MobileScannerController _controller =
  MobileScannerController();
  final stt.SpeechToText _speech = stt.SpeechToText();

  bool _scanned = false;
  bool _loading = false;
  bool _torchOn = false;
  bool _speechReady = false;
  bool _isListening = false;

  String? _barcode;
  String? _error;
  Map<String, dynamic>? _product;
  String _statusMessage = 'Center the food barcode in front of your camera.';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initSpeech();
    Future.delayed(const Duration(milliseconds: 600), () {
      if (mounted) {
        widget.speak(
          'Barcode scanner active. Hold your phone steady and center the food barcode in front of the camera. Voice commands are live.',
        );
      }
    });
  }

  Future<void> _initSpeech() async {
    try {
      final ok = await _speech.initialize(
        onError: (e) {
          if (mounted) {
            setState(() => _statusMessage = 'Center barcode in camera view.');
          }
        },
        onStatus: (status) {
          if ((status == 'done' || status == 'notListening') &&
              mounted &&
              !_scanned) {
            Future.delayed(const Duration(milliseconds: 500), () {
              if (mounted && !_scanned) {
                _startContinuousListening();
              }
            });
          }
        },
      );
      if (mounted) {
        setState(() => _speechReady = ok);
        if (ok) {
          _startContinuousListening();
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _speechReady = false);
      }
    }
  }

  Future<void> _startContinuousListening() async {
    if (!_speechReady || !mounted || _scanned) return;
    if (_speech.isListening) return;

    setState(() => _isListening = true);

    try {
      await _speech.listen(
        onResult: (result) async {
          if (result.finalResult) {
            final text = result.recognizedWords.trim().toLowerCase();
            if (text.isNotEmpty) {
              await _handleVoiceCommand(text);
            }
            if (mounted && !_scanned) {
              _startContinuousListening();
            }
          }
        },
        listenOptions: stt.SpeechListenOptions(
          listenFor: const Duration(seconds: 25),
          pauseFor: const Duration(seconds: 3),
          localeId: widget.language == 'Bengali'
              ? 'bn-IN'
              : widget.language == 'Hindi'
              ? 'hi-IN'
              : 'en-US',
        ),
      );
    } catch (_) {}
  }

  Future<void> _handleVoiceCommand(String c) async {
    if (c.contains('scan again') || c.contains('scan') || c.contains('restart')) {
      await widget.speak('Restarting camera. Center the barcode in front of your camera.');
      await _scanAgain();
    } else if (c.contains('repeat') || c.contains('again') || c.contains('read')) {
      if (_product != null) {
        await widget.speak(_speechSummary(_product!));
      } else if (_error != null) {
        await widget.speak(_error!);
      } else {
        await widget.speak('No product scanned yet. Center the barcode in front of your camera.');
      }
    } else if (c.contains('flashlight') || c.contains('torch') || c.contains('light')) {
      await _controller.toggleTorch();
      if (mounted) {
        setState(() => _torchOn = !_torchOn);
      }
      await widget.speak(_torchOn ? 'Flashlight turned on' : 'Flashlight turned off');
    } else if (c.contains('back') || c.contains('close') || c.contains('exit')) {
      await _speech.stop();
      await widget.speak('Closing barcode scanner.');
      if (mounted) {
        Navigator.pop(context);
      }
    } else if (c.contains('help')) {
      await widget.speak(
        'Automatic voice guidance active. Center the barcode in front of the camera. Say flashlight to toggle light, repeat to hear details, or back to return.',
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _controller.stop();
      _speech.stop();
    } else if (state == AppLifecycleState.resumed &&
        mounted &&
        !_scanned) {
      _controller.start();
      _startContinuousListening();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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

    setState(() {
      _scanned = true;
      _loading = true;
      _barcode = code;
      _product = null;
      _error = null;
      _statusMessage = 'Barcode detected: $code. Looking up product...';
    });

    await _speech.stop();

    // Vibrate when a barcode is detected.
    try {
      if (await Vibration.hasVibrator()) {
        await Vibration.vibrate(duration: 200);
      }
    } catch (e) {
      debugPrint('Vibration failed: $e');
    }

    await widget.speak('Barcode detected. Looking up product information.');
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
      final nonNullProduct = foundProduct;
      setState(() {
        _product = nonNullProduct;
        _error = null;
        _loading = false;
        _statusMessage = 'Product found: ${_name(nonNullProduct)}';
      });

      await widget.speak(_speechSummary(nonNullProduct));
      return;
    }

    setState(() {
      _error =
      'This barcode ($code) was not found in the available databases. '
          'Please scan the printed product label to retrieve '
          'additional information.';
      _loading = false;
      _statusMessage = _error!;
    });

    await widget.speak(
      'This product was not found in the available databases. '
          'Please use the label scanner to read the package.',
    );
  }

  String _text(dynamic value) {
    if (value == null) return 'Not available';
    final result = value.toString().trim();
    return result.isEmpty ? 'Not available' : result;
  }

  String _name(Map<String, dynamic> product) {
    return _text(
      product['product_name'] ?? product['product_name_en'],
    );
  }

  String _ingredients(Map<String, dynamic> product) {
    if (widget.language == 'English') {
      return _text(
        product['ingredients_text_en'] ??
            product['ingredients_text'],
      );
    }
    return _text(product['ingredients_text']);
  }

  String _allergens(Map<String, dynamic> product) {
    if (widget.language == 'English') {
      return _text(
        product['allergens_en'] ?? product['allergens'],
      );
    }
    return _text(product['allergens']);
  }

  String _nutrition(Map<String, dynamic> product) {
    final raw = product['nutriments'];
    if (raw is! Map) return 'Nutrition information unavailable.';

    final nutrition = Map<String, dynamic>.from(raw);
    final values = <String>[];

    void add(String key, String label, String unit) {
      final value = nutrition['${key}_100g'];
      if (value != null) {
        values.add('$label: $value $unit per 100 g');
      }
    }

    add('energy-kcal', 'Energy', 'kcal');
    add('fat', 'Fat', 'g');
    add('saturated-fat', 'Saturated fat', 'g');
    add('carbohydrates', 'Carbohydrates', 'g');
    add('sugars', 'Sugars', 'g');
    add('proteins', 'Protein', 'g');
    add('salt', 'Salt', 'g');

    return values.isEmpty
        ? 'Nutrition information unavailable.'
        : values.join('\n');
  }

  String _formatUsdaNutrition(Map<String, dynamic> data) {
    final nutrients = data['nutrients'];

    if (nutrients is! Map || nutrients.isEmpty) {
      return 'No supplementary nutrition information available.';
    }

    final lines = <String>[
      'Source: USDA FoodData Central',
      'Food: ${_text(data['description'])}',
      'Brand: ${_text(data['brandOwner'])}',
    ];

    for (final entry in nutrients.entries) {
      lines.add('${entry.key}: ${entry.value}');
    }

    lines.add(
      'These values may not represent the exact scanned product. '
          'Always check the package nutrition label.',
    );

    return lines.join('\n');
  }

  static final Map<String, List<String>> allergenSynonyms = {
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
    'nut': ['almond', 'walnut', 'cashew', 'pistachio', 'hazelnut', 'macadamia', 'pecan', 'nut', 'nuts'],
    'nuts': ['almond', 'walnut', 'cashew', 'pistachio', 'hazelnut', 'macadamia', 'pecan', 'nut', 'nuts'],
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

  double? _extractNutrient(Map<String, dynamic> product, List<String> keys) {
    final nutriments = product['nutriments'];
    if (nutriments is Map) {
      for (final key in keys) {
        final variants = [
          '${key}_100g',
          '${key}_value',
          '${key}_serving',
          key,
        ];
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

  List<String> _cleanAllergyTokens(String raw) {
    if (raw.trim().isEmpty) return [];

    final rawTokens = raw.toLowerCase().split(RegExp(r'[,;]'));
    final cleaned = <String>[];
    final noiseWords = RegExp(r'\b(allergy|allergies|intolerance|sensitivity|sensitive|problem|issues|issue|free|diet|disease|type\s*\d*)\b');

    for (var token in rawTokens) {
      token = token.replaceAll(noiseWords, '').trim();
      if (token.isEmpty) continue;

      if (token.endsWith('ies')) {
        cleaned.add('${token.substring(0, token.length - 3)}y');
      } else if (token.endsWith('es') && token.length > 3) {
        cleaned.add(token.substring(0, token.length - 2));
      } else if (token.endsWith('s') && !token.endsWith('ss') && token.length > 3) {
        cleaned.add(token.substring(0, token.length - 1));
      }
      cleaned.add(token);
    }

    return cleaned.toSet().toList();
  }

  String _quantity(Map<String, dynamic> product) {
    final q = product['quantity']?.toString().trim();
    if (q != null && q.isNotEmpty && q != 'Not available') return q;

    final pq = product['product_quantity']?.toString().trim();
    final pqu = product['product_quantity_unit']?.toString().trim() ?? '';
    if (pq != null && pq.isNotEmpty) {
      return '$pq $pqu'.trim();
    }

    final ss = product['serving_size']?.toString().trim();
    if (ss != null && ss.isNotEmpty) return ss;

    return 'Not specified';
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
        val.forEach((k, v) => add(v));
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

  String _evaluateFoodForUser(Map<String, dynamic> product) {
    final name = widget.userProfile['name']?.trim() ?? '';
    final allergiesStr = widget.userProfile['allergies']?.trim() ?? '';
    final bp = widget.userProfile['bloodPressure']?.toLowerCase().trim() ?? '';
    final cholesterolStr = widget.userProfile['cholesterol']?.toLowerCase().trim() ?? '';
    final sugarLevel = widget.userProfile['sugarLevel']?.toLowerCase().trim() ?? '';
    final diet = widget.userProfile['diet']?.toLowerCase().trim() ?? '';

    final fullText = _getAllScannedProductText(product);

    final allergyTokens = _cleanAllergyTokens(allergiesStr);

    final detectedAllergies = <String>[];
    for (final allergy in allergyTokens) {
      if (allergy.isEmpty) continue;

      final termsToSearch = allergenSynonyms[allergy] ?? [allergy];
      bool match = false;
      for (final term in termsToSearch) {
        if (fullText.contains(term)) {
          match = true;
          break;
        }
      }
      if (match) {
        detectedAllergies.add(allergy);
      }
    }

    final sugars = _extractNutrient(product, ['sugars', 'sugar']);
    final sodium = _extractNutrient(product, ['sodium']);
    final salt = _extractNutrient(product, ['salt']);
    final satFat = _extractNutrient(product, ['saturated-fat', 'sat-fat']);

    final greeting = name.isNotEmpty ? '$name, ' : '';

    // 1. Direct Allergy Match
    if (detectedAllergies.isNotEmpty) {
      final allergyText = detectedAllergies.join(", ");
      return '${greeting}this product is NOT safe for your health because it contains $allergyText. Because you have a $allergyText allergy, you cannot eat this.';
    }

    // 2. Specific User Medical Condition Conflicts
    final healthReasons = <String>[];
    final healthConditions = <String>[];

    // Blood Pressure / Sodium check
    final isBpActive = bp.isNotEmpty && !bp.contains('normal') && !bp.contains('low') && bp != 'no' && bp != 'none' && bp != 'ok';
    if (isBpActive) {
      final isHighSodium = (sodium != null && sodium > 0.3) || (salt != null && salt > 0.75) || fullText.contains('salt') || fullText.contains('sodium') || fullText.contains('salted') || fullText.contains('msg');
      if (isHighSodium) {
        healthReasons.add('high sodium content');
        healthConditions.add('high blood pressure');
      }
    }

    // Cholesterol / Saturated Fat check
    final isCholesterolActive = cholesterolStr.isNotEmpty && !cholesterolStr.contains('normal') && cholesterolStr != 'no' && cholesterolStr != 'none' && cholesterolStr != 'ok';
    if (isCholesterolActive) {
      final isHighSatFat = (satFat != null && satFat > 3.0) || fullText.contains('saturated fat') || fullText.contains('palm oil') || fullText.contains('butter') || fullText.contains('ghee') || fullText.contains('lard') || fullText.contains('trans fat') || fullText.contains('hydrogenated') || fullText.contains('margarine');
      if (isHighSatFat) {
        healthReasons.add('high saturated fat');
        healthConditions.add('high cholesterol');
      }
    }

    // Sugar / Diabetes check
    final isSugarActive = sugarLevel.isNotEmpty && !sugarLevel.contains('normal') && sugarLevel != 'no' && sugarLevel != 'none' && sugarLevel != 'ok';
    if (isSugarActive) {
      final isHighSugar = (sugars != null && sugars > 5.0) || fullText.contains('sugar') || fullText.contains('syrup') || fullText.contains('glucose') || fullText.contains('sucrose') || fullText.contains('fructose') || fullText.contains('sweetener') || fullText.contains('dextrose') || fullText.contains('jaggery') || fullText.contains('maltose');
      if (isHighSugar) {
        healthReasons.add('high sugar content');
        healthConditions.add('diabetes');
      }
    }

    // Dietary Preference check
    if (diet.contains('vegan')) {
      final nonVegan = ['milk', 'dairy', 'butter', 'cheese', 'whey', 'egg', 'meat', 'chicken', 'fish', 'gelatin', 'gelatine', 'honey'];
      final foundNonVegan = nonVegan.where((item) => fullText.contains(item)).toList();
      if (foundNonVegan.isNotEmpty) {
        healthReasons.add('non-vegan ingredients (${foundNonVegan.take(2).join(", ")})');
        healthConditions.add('a vegan diet restriction');
      }
    } else if (diet.contains('veg') && !diet.contains('non')) {
      final nonVeg = ['meat', 'chicken', 'pork', 'beef', 'bacon', 'fish', 'gelatin', 'gelatine', 'carmine'];
      final foundNonVeg = nonVeg.where((item) => fullText.contains(item)).toList();
      if (foundNonVeg.isNotEmpty) {
        healthReasons.add('non-vegetarian ingredients (${foundNonVeg.take(2).join(", ")})');
        healthConditions.add('a vegetarian diet restriction');
      }
    }

    if (healthReasons.isNotEmpty && healthConditions.isNotEmpty) {
      return '${greeting}this product is NOT safe for your health due to ${healthReasons.join(" and ")}. Because you have ${healthConditions.join(" and ")}, you cannot eat this.';
    }

    // 3. General Health / Nutritional Warnings
    final healthWarnings = <String>[];
    if (sugars != null && sugars > 15.0) {
      healthWarnings.add('high sugar content (${sugars.toStringAsFixed(1)}g per 100g)');
    }
    if (sodium != null && sodium > 0.6) {
      healthWarnings.add('high sodium content');
    }
    if (satFat != null && satFat > 5.0) {
      healthWarnings.add('high saturated fat content');
    }

    if (healthWarnings.isNotEmpty) {
      return '${greeting}this product is NOT safe for your health due to ${healthWarnings.join(" and ")}. You cannot eat this.';
    }

    // 4. Safe for user health
    return '${greeting}this product is safe for your health based on your profile. You can eat this.';
  }

  String _speechSummary(Map<String, dynamic> product) {
    final productName = _name(product);
    final quantity = _quantity(product);
    final safetyEvaluation = _evaluateFoodForUser(product);

    return 'Product name: $productName. Quantity: $quantity. $safetyEvaluation';
  }

  Widget _detail(String title, String value) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 6),
            SelectableText(value),
          ],
        ),
      ),
    );
  }

  Future<void> _scanAgain() async {
    if (!mounted || _loading) return;

    setState(() {
      _scanned = false;
      _barcode = null;
      _product = null;
      _error = null;
      _torchOn = false;
      _statusMessage = 'Hold phone steady and center the barcode in the camera view.';
    });

    await widget.speak('Camera restarted. Center the food barcode in front of your camera.');

    await Future<void>.delayed(
      const Duration(milliseconds: 300),
    );

    if (!mounted) return;

    try {
      await _controller.start();
      _startContinuousListening();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _scanned = true;
        _error = 'Could not restart the camera. '
            'Please close the scanner and open it again.';
        _statusMessage = _error!;
      });
      await widget.speak(_error!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = _product;
    final imageUrl = product?['image_front_url']?.toString();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Voice-Guided Barcode Scanner'),
        actions: [
          IconButton(
            tooltip: 'Toggle flashlight',
            onPressed: () async {
              await _controller.toggleTorch();
              if (mounted) {
                setState(() => _torchOn = !_torchOn);
              }
              await widget.speak(_torchOn ? 'Flashlight turned on' : 'Flashlight turned off');
            },
            icon: Icon(
              _torchOn ? Icons.flash_on : Icons.flash_off,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Semantics(
              header: true,
              child: Text(
                'Hold phone steady and center the food barcode in front of your camera.',
                style: Theme.of(context).textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: Colors.blue.shade50,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(Icons.record_voice_over, color: Color(0xFF145DA0), size: 30),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text('Automatic Voice Assist Active', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              const SizedBox(width: 6),
                              if (_isListening)
                                Icon(Icons.mic, size: 18, color: Colors.red.shade700),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _statusMessage,
                            style: const TextStyle(fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!_scanned) ...[
              const SizedBox(height: 16),
              Visibility(
                visible: !_scanned,
                maintainState: true,
                child: SizedBox(
                  height: 260,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: MobileScanner(
                      controller: _controller,
                      onDetect: _onDetect,
                    ),
                  ),
                ),
              ),
            ],
            if (_loading) ...[
              const SizedBox(height: 20),
              const Center(child: CircularProgressIndicator(semanticsLabel: 'Looking up product information')),
              const SizedBox(height: 8),
              const Text(
                'Looking up product information across multiple databases...',
                textAlign: TextAlign.center,
              ),
            ],
            if (_barcode != null) ...[
              const SizedBox(height: 12),
              _detail('Barcode number', _barcode!),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              _detail('Result', _error!),
            ],
            if (product != null) ...[
              const SizedBox(height: 16),
              if (imageUrl != null &&
                  imageUrl.startsWith('https://'))
                Image.network(
                  imageUrl,
                  height: 160,
                  errorBuilder: (_, __, ___) =>
                  const SizedBox.shrink(),
                ),
              Text(
                _name(product),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Card(
                color: _evaluateFoodForUser(product).contains('NOT safe')
                    ? Colors.red.shade50
                    : Colors.green.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(
                        _evaluateFoodForUser(product).contains('NOT safe')
                            ? Icons.warning_amber_rounded
                            : Icons.check_circle_outline,
                        color: _evaluateFoodForUser(product).contains('NOT safe')
                            ? Colors.red.shade800
                            : Colors.green.shade800,
                        size: 32,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _evaluateFoodForUser(product),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: _evaluateFoodForUser(product).contains('NOT safe')
                                ? Colors.red.shade900
                                : Colors.green.shade900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (product['data_source'] != null)
                _detail('Data Source', _text(product['data_source'])),
              _detail('Brand', _text(product['brands'])),
              _detail('Quantity', _quantity(product)),
              _detail('Product Description', _text(product['description'])),
              _detail('Personalized Health & Allergy Analysis', _evaluateFoodForUser(product)),
              _detail('Ingredients', _ingredients(product)),
              _detail('Manufacturer', _text(product['manufacturer'])),
              _detail('Allergens', _allergens(product)),
              _detail(
                'Nutrition per 100 g',
                _nutrition(product),
              ),
              if (product['usda_nutrition'] is Map) ...[
                const SizedBox(height: 8),
                _detail(
                  'Supplementary USDA Nutrition',
                  _formatUsdaNutrition(
                    Map<String, dynamic>.from(
                      product['usda_nutrition'],
                    ),
                  ),
                ),
              ],
              _detail(
                'Nutri-Score',
                _text(product['nutrition_grades']),
              ),
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Database information can be incomplete or '
                        'outdated. Missing allergen information does not '
                        'mean allergen-free. A barcode scan cannot prove '
                        'that a food is safe to eat.',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Semantics(
                button: true,
                label: 'Read Product Information Again',
                child: FilledButton.icon(
                  onPressed: () =>
                      widget.speak(_speechSummary(product)),
                  icon: const Icon(Icons.volume_up),
                  label: const Text('Read Product Information Again'),
                ),
              ),
            ],
            if (_scanned && !_loading) ...[
              const SizedBox(height: 12),
              Semantics(
                button: true,
                label: 'Scan Another Product',
                child: OutlinedButton.icon(
                  onPressed: _scanAgain,
                  icon: const Icon(Icons.qr_code_scanner),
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
