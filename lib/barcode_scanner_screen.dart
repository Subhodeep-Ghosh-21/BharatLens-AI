import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:vibration/vibration.dart';

import 'food_product_api_service.dart';

class BarcodeScannerScreen extends StatefulWidget {
  final String language;
  final Future<void> Function(String) speak;
  final Map<String, String> userProfile;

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

  String _evaluateFoodForUser(Map<String, dynamic> product) {
    final name = widget.userProfile['name']?.trim() ?? '';
    final allergiesStr = widget.userProfile['allergies']?.toLowerCase().trim() ?? '';

    final ingredients = _ingredients(product).toLowerCase();
    final allergens = _allergens(product).toLowerCase();
    final productName = _name(product).toLowerCase();

    final allergyList = allergiesStr.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    final detectedAllergies = <String>[];
    for (final allergy in allergyList) {
      if (allergy.isNotEmpty && (ingredients.contains(allergy) || allergens.contains(allergy) || productName.contains(allergy))) {
        detectedAllergies.add(allergy);
      }
    }

    final nutriments = product['nutriments'];
    double? sugars;
    double? sodium;
    if (nutriments is Map) {
      sugars = double.tryParse(nutriments['sugars_100g']?.toString() ?? '');
      sodium = double.tryParse(nutriments['sodium_100g']?.toString() ?? '');
    }

    final nutriScore = _text(product['nutrition_grades']).toUpperCase();

    final messages = <String>[];

    if (name.isNotEmpty) {
      messages.add('Personalized health check for $name:');
    } else {
      messages.add('Personalized health check:');
    }

    if (detectedAllergies.isNotEmpty) {
      messages.add('⚠️ CRITICAL ALLERGY WARNING: This product contains or mentions ${detectedAllergies.join(", ")} which matches your recorded allergies. Do not consume!');
    } else if (allergyList.isNotEmpty) {
      messages.add('✓ No direct matches found for your recorded allergies (${allergyList.join(", ")}). Always check ingredient labels.');
    } else {
      messages.add('No user allergies recorded in your profile. Update your profile if you have food allergies.');
    }

    if (nutriScore == 'A' || nutriScore == 'B') {
      messages.add('Food Quality: Excellent health rating (Nutri-Score $nutriScore). This is a genuinely good food choice.');
    } else if (nutriScore == 'C') {
      messages.add('Food Quality: Moderate health rating (Nutri-Score C). Consume in moderation.');
    } else if (nutriScore == 'D' || nutriScore == 'E') {
      messages.add('Food Quality Warning: Poor health rating (Nutri-Score $nutriScore). High in sugar, salt, or calories.');
    }

    if (sugars != null && sugars > 15.0) {
      messages.add('Sugar alert: High sugar content (${sugars.toStringAsFixed(1)}g per 100g).');
    }

    if (sodium != null && sodium > 0.6) {
      messages.add('Sodium alert: High sodium content (${(sodium * 1000).toStringAsFixed(0)}mg per 100g).');
    }

    return messages.join(' ');
  }

  String _speechSummary(Map<String, dynamic> product) {
    return 'Barcode scan completed. '
        'Product name: ${_name(product)}. '
        'Brand: ${_text(product['brands'])}. '
        'Quantity: ${_text(product['quantity'])}. '
        'Ingredients: ${_ingredients(product)}. '
        'Allergens: ${_allergens(product)}. '
        'Nutrition information: ${_nutrition(product)}. '
        '${_evaluateFoodForUser(product)} '
        'This information may be incomplete or outdated. '
        'Always check the product package. '
        'This scan does not confirm food safety.';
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
              if (product['data_source'] != null)
                _detail('Data Source', _text(product['data_source'])),
              _detail('Brand', _text(product['brands'])),
              _detail('Quantity', _text(product['quantity'])),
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
