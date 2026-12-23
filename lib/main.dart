import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:vibration/vibration.dart';

import 'barcode_scanner_screen.dart';
import 'live_label_scanner_screen.dart';

void main() => runApp(const PackSureApp());

ThemeData _buildTheme(Brightness brightness) {
  const seed = Color(0xFF0B5D6B);
  final scheme = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
  );
  final isDark = brightness == Brightness.dark;

  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor:
        isDark ? const Color(0xFF0E1517) : const Color(0xFFF3F7F8),
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 1,
      backgroundColor:
          isDark ? const Color(0xFF0E1517) : const Color(0xFFF3F7F8),
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.2,
      ),
    ),
    cardTheme: CardTheme(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: isDark ? const Color(0xFF162124) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: scheme.outlineVariant.withOpacity(isDark ? 0.35 : 0.6),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        side: BorderSide(color: scheme.outlineVariant),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withOpacity(0.35),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.outlineVariant.withOpacity(0.7)),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      backgroundColor: isDark ? const Color(0xFF162124) : Colors.white,
    ),
  );
}

class PackSureApp extends StatelessWidget {
  const PackSureApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'PackSureAI',
        debugShowCheckedModeBanner: false,
        theme: _buildTheme(Brightness.light),
        darkTheme: _buildTheme(Brightness.dark),
        themeMode: ThemeMode.system,
        home: const PackSureHome(),
      );
}

class ScanResult {
  final String rawText;
  final String ignoredText;
  final String productName;
  final String mrp;
  final String quantity;
  final String manufacturer;
  final String dateInfo;
  final String ingredientsText;
  final List<String> ingredientsList;
  final String allergenAdvice;
  final Map<String, String> nutritionFacts;
  final Set<String> flaggedIngredients;
  final List<String> found;
  final List<String> missing;
  final SafetyEvaluation evaluation;
  final bool labelBoxDetected;
  final int usedBlocks;
  final int totalBlocks;
  final String? imagePath;
  final Rect? labelBox;
  final Size? imageSize;

  const ScanResult({
    required this.rawText,
    required this.ignoredText,
    required this.productName,
    required this.mrp,
    required this.quantity,
    required this.manufacturer,
    required this.dateInfo,
    required this.ingredientsText,
    required this.ingredientsList,
    required this.allergenAdvice,
    required this.nutritionFacts,
    required this.flaggedIngredients,
    required this.found,
    required this.missing,
    required this.evaluation,
    required this.labelBoxDetected,
    required this.usedBlocks,
    required this.totalBlocks,
    this.imagePath,
    this.labelBox,
    this.imageSize,
  });

  /// Speaks only the quantity and personalized safety result.
  String get spoken {
    final qty = quantity.isEmpty ? 'not detected' : quantity;
    return 'Quantity: $qty. ${evaluation.badgeTitle}. ${evaluation.message}';
  }
}

class _DetectedLabelRegion {
  final String focusedText;
  final String ignoredText;
  final Rect? labelBox;
  final bool detected;
  final int usedBlocks;
  final int totalBlocks;

  const _DetectedLabelRegion({
    required this.focusedText,
    required this.ignoredText,
    required this.labelBox,
    required this.detected,
    required this.usedBlocks,
    required this.totalBlocks,
  });
}

class PackSureHome extends StatefulWidget {
  const PackSureHome({super.key});
  @override
  State<PackSureHome> createState() => _PackSureHomeState();
}

class _VoiceCommandItem {
  final String phrase;
  final String description;
  final IconData icon;
  final String action;

  const _VoiceCommandItem({
    required this.phrase,
    required this.description,
    required this.icon,
    required this.action,
  });
}

class _PackSureHomeState extends State<PackSureHome>
    with WidgetsBindingObserver {
  static const List<_VoiceCommandItem> _voiceCommands = [
    _VoiceCommandItem(
      phrase: '"Scan label" / "Scan product"',
      description: 'Open camera to read ingredients & quantity',
      icon: Icons.document_scanner_rounded,
      action: 'scan label',
    ),
    _VoiceCommandItem(
      phrase: '"Scan barcode"',
      description: 'Open voice-guided barcode scanner',
      icon: Icons.qr_code_scanner_rounded,
      action: 'scan barcode',
    ),
    _VoiceCommandItem(
      phrase: '"Gallery" / "Upload photo"',
      description: 'Pick a product label photo from gallery',
      icon: Icons.photo_library_outlined,
      action: 'gallery',
    ),
    _VoiceCommandItem(
      phrase: '"Repeat" / "Read result"',
      description: 'Speak the latest scan result again',
      icon: Icons.volume_up_rounded,
      action: 'repeat',
    ),
    _VoiceCommandItem(
      phrase: '"Stop talking" / "Quiet"',
      description: 'Stop current speech playback',
      icon: Icons.stop_circle_outlined,
      action: 'stop talking',
    ),
    _VoiceCommandItem(
      phrase: '"Quantity" / "Weight"',
      description: 'Read detected net quantity',
      icon: Icons.scale_outlined,
      action: 'quantity',
    ),
    _VoiceCommandItem(
      phrase: '"Price" / "MRP"',
      description: 'Read detected retail price',
      icon: Icons.currency_rupee_rounded,
      action: 'price',
    ),
    _VoiceCommandItem(
      phrase: '"Ingredients"',
      description: 'Read detected ingredients & allergen info',
      icon: Icons.list_alt_rounded,
      action: 'ingredients',
    ),
    _VoiceCommandItem(
      phrase: '"Warnings" / "Missing"',
      description: 'Read missing mandatory label fields',
      icon: Icons.warning_amber_rounded,
      action: 'warnings',
    ),
    _VoiceCommandItem(
      phrase: '"Health profile" / "Profile"',
      description: 'Open your allergies & health settings',
      icon: Icons.person_outline_rounded,
      action: 'profile',
    ),
    _VoiceCommandItem(
      phrase: '"History"',
      description: 'Open recent scans from this session',
      icon: Icons.history_rounded,
      action: 'history',
    ),
    _VoiceCommandItem(
      phrase: '"Settings" / "Language"',
      description: 'Open language & accessibility settings',
      icon: Icons.tune_rounded,
      action: 'settings',
    ),
    _VoiceCommandItem(
      phrase: '"Close" / "Back"',
      description: 'Close the open popup sheet',
      icon: Icons.close_rounded,
      action: 'close',
    ),
    _VoiceCommandItem(
      phrase: '"Help"',
      description: 'Hear a summary of available commands',
      icon: Icons.help_outline_rounded,
      action: 'help',
    ),
    _VoiceCommandItem(
      phrase: '"Stop voice" / "Voice off"',
      description: 'Turn off continuous voice control',
      icon: Icons.mic_off_rounded,
      action: 'stop voice',
    ),
  ];

  final _tts = FlutterTts();
  OnDeviceTranslator? _translator;
  String? _translatorLanguage;
  final _picker = ImagePicker();
  final _speech = stt.SpeechToText();
  final _recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  TextRecognizer? _devanagariRecognizer;

  bool _busy = false;
  bool _ttsOn = true;
  bool _voiceOn = true;
  bool _speechReady = false;
  bool _isSpeaking = false;
  bool _voiceLoopActive = false;
  bool _isListening = false;
  bool _restartScheduled = false;
  bool _inBarcodeScreen = false;
  bool _handledThisListen = false;
  bool _sheetOpen = false;
  String _pendingWords = '';
  String _speechLocale = 'en-US';
  String _lastHeard = '';
  String _lastAction = '';
  double _soundLevel = 0.0;
  Timer? _ttsWatchdog;

  String _language = 'English';
  String _locale = 'en-US';
  String _status = 'Ready to scan a packaged product.';
  ScanResult? _result;
  String _lastSpokenText = '';
  final List<ScanResult> _history = [];

  // User Profile fields
  String _userName = '';
  String _userAge = '';
  String _userHeight = '';
  String _userWeight = '';
  String _userAllergies = '';
  String _userBloodPressure = '';
  String _userCholesterol = '';
  String _userSugarLevel = '';
  String _userDiet = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tts.setStartHandler(() {
      if (mounted) setState(() => _isSpeaking = true);
    });
    _tts.setCompletionHandler(() {
      _ttsWatchdog?.cancel();
      if (mounted) setState(() => _isSpeaking = false);
      _scheduleVoiceRestart(delayMs: 500);
    });
    _tts.setCancelHandler(() {
      _ttsWatchdog?.cancel();
      if (mounted) setState(() => _isSpeaking = false);
    });
    _tts.setErrorHandler((_) {
      _ttsWatchdog?.cancel();
      if (mounted) setState(() => _isSpeaking = false);
      _scheduleVoiceRestart(delayMs: 500);
    });
    _loadPrefs();
    _initSpeech();
    _configureTts();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _speech.stop();
      if (mounted) setState(() => _isListening = false);
    } else if (state == AppLifecycleState.resumed &&
        _voiceLoopActive &&
        !_inBarcodeScreen &&
        !_isSpeaking) {
      _scheduleVoiceRestart(delayMs: 500);
    }
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    _language = p.getString('language') ?? 'English';
    _locale = p.getString('locale') ?? 'en-US';
    _ttsOn = p.getBool('tts') ?? true;
    _voiceOn = p.getBool('voice') ?? true;
    _userName = p.getString('user_name') ?? '';
    _userAge = p.getString('user_age') ?? '';
    _userHeight = p.getString('user_height') ?? '';
    _userWeight = p.getString('user_weight') ?? '';
    _userAllergies = p.getString('user_allergies') ?? '';
    _userBloodPressure = p.getString('user_blood_pressure') ?? '';
    _userCholesterol = p.getString('user_cholesterol') ?? '';
    _userSugarLevel = p.getString('user_sugar_level') ?? '';
    _userDiet = p.getString('user_diet') ?? '';
    if (mounted) setState(() {});
    await _configureTts();
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('language', _language);
    await p.setString('locale', _locale);
    await p.setBool('tts', _ttsOn);
    await p.setBool('voice', _voiceOn);
    await p.setString('user_name', _userName);
    await p.setString('user_age', _userAge);
    await p.setString('user_height', _userHeight);
    await p.setString('user_weight', _userWeight);
    await p.setString('user_allergies', _userAllergies);
    await p.setString('user_blood_pressure', _userBloodPressure);
    await p.setString('user_cholesterol', _userCholesterol);
    await p.setString('user_sugar_level', _userSugarLevel);
    await p.setString('user_diet', _userDiet);
  }

  Future<void> _configureTts() async {
    await _tts.setLanguage(_locale);
    await _tts.setSpeechRate(0.45);
    await _tts.setPitch(1.0);
  }

  Future<void> _say(String text) async {
    if (!_ttsOn) return;
    if (_speech.isListening) {
      await _speech.stop();
      if (mounted) setState(() => _isListening = false);
    }
    await _tts.stop();
    _lastSpokenText = text;
    if (mounted) setState(() => _isSpeaking = true);

    // Safety watchdog so _isSpeaking can never lock out the mic if Android TTS skips completion.
    _ttsWatchdog?.cancel();
    _ttsWatchdog = Timer(const Duration(seconds: 12), () {
      if (mounted) setState(() => _isSpeaking = false);
      _scheduleVoiceRestart(delayMs: 400);
    });

    try {
      var spoken = text;
      if (_language != 'English') {
        if (_translator == null || _translatorLanguage != _language) {
          await _translator?.close();
          _translator = OnDeviceTranslator(
            sourceLanguage: TranslateLanguage.english,
            targetLanguage: _language == 'Bengali'
                ? TranslateLanguage.bengali
                : TranslateLanguage.hindi,
          );
          _translatorLanguage = _language;
        }
        spoken = await _translator!.translateText(text);
      }
      await _configureTts();
      final result = await _tts.speak(spoken);
      if (result != 1) {
        _ttsWatchdog?.cancel();
        if (mounted) setState(() => _isSpeaking = false);
        _scheduleVoiceRestart(delayMs: 400);
      }
    } catch (_) {
      try {
        final fallback = await _tts.speak(text);
        if (fallback != 1) {
          _ttsWatchdog?.cancel();
          if (mounted) setState(() => _isSpeaking = false);
          _scheduleVoiceRestart(delayMs: 400);
        }
      } catch (_) {
        _ttsWatchdog?.cancel();
        if (mounted) setState(() => _isSpeaking = false);
        _scheduleVoiceRestart(delayMs: 400);
      }
    }
  }

  Future<void> _stopTalking() async {
    await _tts.stop();
    if (mounted) setState(() => _isSpeaking = false);
  }

  Future<void> _toggleTalking() async {
    if (_isSpeaking) {
      await _stopTalking();
    } else if (_result != null) {
      await _say(_result!.spoken);
    } else if (_lastSpokenText.isNotEmpty) {
      await _say(_lastSpokenText);
    } else {
      await _say('Ready to scan a packaged product.');
    }
  }

  Future<void> _initSpeech() async {
    try {
      final ok = await _speech.initialize(
        onError: (e) {
          if (!mounted) return;
          final msg = e.errorMsg;
          final silentError =
              msg == 'error_no_match' || msg == 'error_speech_timeout';
          final busyError = msg == 'error_busy' || msg == 'error_client';
          setState(() {
            _isListening = false;
            _soundLevel = 0.0;
            if (!silentError && !busyError) {
              _status = 'Voice error: $msg';
            }
          });
          if (msg == 'error_permission') {
            _voiceLoopActive = false;
            return;
          }
          if (_voiceLoopActive && !_inBarcodeScreen && !_isSpeaking) {
            if (busyError) {
              _speech.cancel();
            }
            _scheduleVoiceRestart(
              delayMs: silentError ? 300 : (busyError ? 900 : 1200),
            );
          }
        },
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'listening') {
            setState(() => _isListening = true);
          } else if (status == 'done' || status == 'notListening') {
            setState(() => _isListening = false);
            // Android often fires done/notListening before finalResult arrives.
            if (!_handledThisListen &&
                _pendingWords.trim().isNotEmpty &&
                _voiceLoopActive &&
                !_inBarcodeScreen) {
              final heard = _pendingWords.trim();
              _pendingWords = '';
              _handledThisListen = true;
              setState(() => _lastHeard = heard);
              _handleCommand(heard.toLowerCase());
            }
            if (_voiceLoopActive && !_inBarcodeScreen && !_isSpeaking && !_busy) {
              _scheduleVoiceRestart(delayMs: 400);
            }
          }
        },
      );
      if (ok) {
        _speechLocale =
            await BarcodeScannerScreen.resolveSpeechLocale(_speech, _language);
      }
      if (mounted) setState(() => _speechReady = ok);
    } catch (_) {
      if (mounted) {
        setState(() {
          _speechReady = false;
          _isListening = false;
        });
      }
    }
  }

  void _scheduleVoiceRestart({int delayMs = 450}) {
    if (_restartScheduled ||
        !mounted ||
        !_voiceLoopActive ||
        _inBarcodeScreen ||
        _isSpeaking ||
        _busy ||
        !_speechReady) {
      return;
    }
    _restartScheduled = true;
    Future.delayed(Duration(milliseconds: delayMs), () {
      _restartScheduled = false;
      if (mounted &&
          _voiceLoopActive &&
          !_inBarcodeScreen &&
          !_isSpeaking &&
          !_busy) {
        _startListeningLoop();
      }
    });
  }

  /// Matches unambiguous full commands in partial speech so actions fire immediately
  /// without waiting for Android's silence timeout.
  String? _matchInstantPartial(String raw) {
    final c = raw.toLowerCase().trim();
    const matches = BarcodeScannerScreen.matchesAnyPhrase;

    if (matches(c, const [
      'stop voice', 'voice off', 'stop listening', 'exit voice', 'turn off voice',
      'वॉइस बंद', 'सुनना बंद', 'आवाज बंद',
      'ভয়েস বন্ধ', 'শোনা বন্ধ',
    ])) {
      return 'stop voice';
    }
    if (matches(c, const [
      'stop talking', 'stop speaking', 'quiet', 'mute',
      'चुप', 'रुको', 'शांत', 'बोलना बंद',
      'চুপ', 'থামো', 'কথা বন্ধ',
    ])) {
      return 'stop talking';
    }
    if (matches(c, const ['scan barcode', 'barcode', 'qr', 'বারকোড', 'बारकोड'])) {
      return 'scan barcode';
    }
    if (matches(c, const ['scan label', 'scan product', 'स्कैन लेबल', 'স্ক্যান লেবেল'])) {
      return 'scan label';
    }
    if (matches(c, const ['open gallery', 'gallery', 'गैलरी', 'গ্যালারি'])) {
      return 'gallery';
    }
    if (matches(c, const ['open profile', 'health profile', 'प्रोफ़ाइल', 'प्रोफाइल', 'প্রোফাইল'])) {
      return 'profile';
    }
    if (matches(c, const ['open history', 'history', 'हिस्ट्री', 'হিস্ট্রি'])) {
      return 'history';
    }
    if (matches(c, const ['open settings', 'settings', 'सेटिंग', 'সেটিং'])) {
      return 'settings';
    }
    if (matches(c, const ['repeat result', 'read result', 'दोहराओ', 'আবার বলো'])) {
      return 'repeat';
    }
    if (_sheetOpen && matches(c, const ['close', 'back', 'वापस', 'पीछे', 'বন্ধ', 'ফিরে'])) {
      return 'close';
    }
    return null;
  }

  Future<void> _startListeningLoop() async {
    if (!_voiceLoopActive ||
        !_speechReady ||
        _inBarcodeScreen ||
        _isSpeaking ||
        _busy ||
        !mounted) {
      return;
    }
    if (_speech.isListening) return;

    _pendingWords = '';
    _handledThisListen = false;

    try {
      await _speech.listen(
        onSoundLevelChange: (level) {
          if (!mounted) return;
          final normalized = (level.clamp(0.0, 10.0)) / 10.0;
          if ((normalized - _soundLevel).abs() > 0.08) {
            setState(() => _soundLevel = normalized);
          }
        },
        onResult: (result) async {
          final heard = result.recognizedWords.trim();
          if (heard.isNotEmpty) {
            _pendingWords = heard;
            if (mounted) setState(() => _lastHeard = heard);
          }

          // Instant execution for unambiguous commands while user finishes speaking.
          if (!_handledThisListen && heard.isNotEmpty) {
            final instant = _matchInstantPartial(heard);
            if (instant != null) {
              _handledThisListen = true;
              _pendingWords = '';
              await _speech.stop();
              if (mounted) setState(() => _isListening = false);
              await _buzz(70);
              await _handleCommand(instant);
              if (mounted &&
                  _voiceLoopActive &&
                  !_inBarcodeScreen &&
                  !_isSpeaking &&
                  !_busy) {
                _scheduleVoiceRestart(delayMs: 550);
              }
              return;
            }
          }

          if (result.finalResult && !_handledThisListen && heard.isNotEmpty) {
            _handledThisListen = true;
            _pendingWords = '';
            await _buzz(70);
            await _handleCommand(heard.toLowerCase());
            if (mounted &&
                _voiceLoopActive &&
                !_inBarcodeScreen &&
                !_isSpeaking &&
                !_busy) {
              _scheduleVoiceRestart(delayMs: 500);
            }
          }
        },
        listenOptions: stt.SpeechListenOptions(
          localeId: _speechLocale,
          listenFor: const Duration(seconds: 20),
          pauseFor: const Duration(seconds: 2),
          partialResults: true,
          cancelOnError: false,
          listenMode: stt.ListenMode.confirmation,
        ),
      );
      if (mounted) {
        setState(() {
          _isListening = true;
          _soundLevel = 0.0;
          _status = 'Listening ($_language)...';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isListening = false;
          _soundLevel = 0.0;
        });
      }
      _scheduleVoiceRestart(delayMs: 1000);
    }
  }

  Future<void> _buzz([int ms = 150]) async {
    try {
      if (await Vibration.hasVibrator()) {
        await Vibration.vibrate(duration: ms);
      } else {
        await SystemSound.play(SystemSoundType.alert);
      }
    } catch (_) {
      await SystemSound.play(SystemSoundType.alert);
    }
  }

  Future<void> _setLanguage(String v) async {
    setState(() {
      _language = v;
      _locale = v == 'Bengali'
          ? 'bn-IN'
          : v == 'Hindi'
              ? 'hi-IN'
              : 'en-US';
    });
    if (_speechReady) {
      _speechLocale = await BarcodeScannerScreen.resolveSpeechLocale(_speech, v);
    }
    await _savePrefs();
    await _configureTts();
    await _say('$v selected. PackSureAI is ready.');
  }

  Future<void> _scan(ImageSource source) async {
    if (_busy) return;

    String? imagePath;
    if (source == ImageSource.camera) {
      // Pause home voice control while LiveLabelScannerScreen runs live AI detection.
      _inBarcodeScreen = true;
      if (_speech.isListening) {
        await _speech.stop();
        if (mounted) setState(() => _isListening = false);
      }

      if (!mounted) {
        _inBarcodeScreen = false;
        return;
      }
      imagePath = await Navigator.push<String>(
        context,
        MaterialPageRoute<String>(
          builder: (_) => LiveLabelScannerScreen(
            language: _language,
            speak: _say,
          ),
        ),
      );
      _inBarcodeScreen = false;

      if (imagePath == null || imagePath.isEmpty) {
        if (mounted) {
          setState(() => _status = 'Label scan cancelled.');
          if (_voiceLoopActive) _scheduleVoiceRestart(delayMs: 600);
        }
        return;
      }
    } else {
      setState(() {
        _busy = true;
        _status = 'Opening gallery for label scan...';
        _result = null;
      });
      await _say('Select a clear photo of the ingredients label.');
      try {
        final file = await _picker.pickImage(
          source: ImageSource.gallery,
          imageQuality: 95,
          maxWidth: 2800,
        );
        if (file == null) {
          if (!mounted) return;
          setState(() {
            _busy = false;
            _status = 'Scan cancelled. You can try again.';
          });
          await _say('Scan cancelled.');
          return;
        }
        imagePath = file.path;
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _status = 'Could not open gallery. Check permissions and try again.';
        });
        await _say('Could not open gallery.');
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      _busy = true;
      _result = null;
      _status = 'Detecting label box and table...';
    });
    await _say('Detecting label box. Please wait.');

    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final latinOcr = await _recognizer.processImage(inputImage);

      // Decode pixel size so we can crop the detected label box & draw its preview overlay.
      Size? imageSize;
      ui.Image? decodedImage;
      try {
        final bytes = await File(imagePath).readAsBytes();
        decodedImage = await decodeImageFromList(bytes);
        imageSize = Size(
          decodedImage.width.toDouble(),
          decodedImage.height.toDouble(),
        );
      } catch (_) {}

      // Stage 1: Detect the label box / nutrition table ROI and ignore background clutter.
      final region = _detectLabelRegion(latinOcr);
      var focusedText = region.focusedText;
      final ignoredText = region.ignoredText;

      // Stage 2: Physically crop the detected label box & run a 2nd-pass high-accuracy OCR on it.
      if (decodedImage != null && region.labelBox != null && region.detected) {
        final croppedText = await _runCroppedSecondPassOcr(
          decodedImage,
          region.labelBox!,
        );
        if (croppedText.trim().length >= (focusedText.trim().length * 0.7)) {
          focusedText = croppedText;
        }
      }
      decodedImage?.dispose();

      // Supplement with Devanagari OCR inside the detected label box when Hindi is active.
      if (_language == 'Hindi') {
        try {
          _devanagariRecognizer ??=
              TextRecognizer(script: TextRecognitionScript.devanagiri);
          final hiOcr = await _devanagariRecognizer!.processImage(inputImage);
          final hiRegion = region.labelBox != null
              ? _extractLinesInsideBox(hiOcr.blocks, region.labelBox!)
              : _detectLabelRegion(hiOcr).focusedText;
          if (hiRegion.trim().isNotEmpty &&
              hiRegion.trim() != focusedText.trim()) {
            focusedText = '$focusedText\n$hiRegion';
          }
        } catch (_) {}
      }

      if (!mounted) return;
      if (focusedText.trim().isEmpty) {
        setState(() {
          _busy = false;
          _status =
              'No label box detected. Hold steady closer to the ingredients table in bright light.';
        });
        await _say(
          'No label box detected. Move closer to the ingredients table in brighter light.',
        );
        await _buzz(400);
        return;
      }

      // Stage 2: Extract fields & evaluate safety ONLY from the detected label box/table.
      final result = _analyse(
        focusedText,
        ignoredText: ignoredText,
        labelBoxDetected: region.detected,
        usedBlocks: region.usedBlocks,
        totalBlocks: region.totalBlocks,
        imagePath: imagePath,
        labelBox: region.labelBox,
        imageSize: imageSize,
      );
      setState(() {
        _result = result;
        _history.insert(0, result);
        _busy = false;
        _status = result.labelBoxDetected
            ? 'Label box detected (${result.usedBlocks}/${result.totalBlocks} blocks). Review below.'
            : 'Used best text cluster. Retake closer to the label table for best accuracy.';
      });
      await _buzz();
      await _say(result.spoken);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Could not scan this image. Check permissions and try again.';
      });
      await _say('Could not scan this image. Check camera permission and try again.');
    }
  }

  /// Crops the photo tightly around [labelBox] and re-runs ML Kit OCR at full resolution
  /// so tiny printed ingredient letters are read much more accurately.
  Future<String> _runCroppedSecondPassOcr(ui.Image fullImage, Rect labelBox) async {
    File? tempCrop;
    try {
      final w = fullImage.width.toDouble();
      final h = fullImage.height.toDouble();
      final padX = labelBox.width * 0.04;
      final padY = labelBox.height * 0.04;
      final src = Rect.fromLTRB(
        (labelBox.left - padX).clamp(0.0, w),
        (labelBox.top - padY).clamp(0.0, h),
        (labelBox.right + padX).clamp(0.0, w),
        (labelBox.bottom + padY).clamp(0.0, h),
      );
      if (src.width < 40 || src.height < 40) return '';

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final dst = Rect.fromLTWH(0, 0, src.width, src.height);
      canvas.drawImageRect(fullImage, src, dst, Paint());
      final cropped = await recorder
          .endRecording()
          .toImage(src.width.round(), src.height.round());
      final byteData = await cropped.toByteData(format: ui.ImageByteFormat.png);
      cropped.dispose();
      if (byteData == null) return '';

      tempCrop = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}packsure_crop_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await tempCrop.writeAsBytes(byteData.buffer.asUint8List(), flush: true);

      final secondOcr = await _recognizer.processImage(
        InputImage.fromFilePath(tempCrop.path),
      );
      final allLines = <TextLine>[];
      final heights = <double>[];
      for (final b in secondOcr.blocks) {
        for (final l in b.lines) {
          allLines.add(l);
          if (l.boundingBox.height > 0) heights.add(l.boundingBox.height);
        }
      }
      heights.sort();
      final medianH = heights.isEmpty ? 24.0 : heights[heights.length ~/ 2];
      return _linesToTableOrderedText(allLines, medianH);
    } catch (_) {
      return '';
    } finally {
      if (tempCrop != null && tempCrop.existsSync()) {
        try {
          tempCrop.deleteSync();
        } catch (_) {}
      }
    }
  }

  /// Detects the label box / nutrition table region from OCR blocks so background
  /// slogans, logos, and unrelated scene text are excluded from extraction.
  _DetectedLabelRegion _detectLabelRegion(RecognizedText ocr) {
    final blocks = ocr.blocks;
    if (blocks.isEmpty) {
      return _DetectedLabelRegion(
        focusedText: ocr.text.trim(),
        ignoredText: '',
        labelBox: null,
        detected: false,
        usedBlocks: 0,
        totalBlocks: 0,
      );
    }

    final allLineHeights = <double>[];
    for (final b in blocks) {
      for (final l in b.lines) {
        if (l.boundingBox.height > 0) allLineHeights.add(l.boundingBox.height);
      }
    }
    allLineHeights.sort();
    final medianLineH = allLineHeights.isEmpty
        ? 24.0
        : allLineHeights[allLineHeights.length ~/ 2];

    final strongKeywords = LiveLabelScannerScreen.strongLabelPattern;
    final secondaryKeywords = LiveLabelScannerScreen.secondaryLabelPattern;
    final unitPattern = LiveLabelScannerScreen.nutritionUnitPattern;

    final scores = <int>[];
    final avgHeights = <double>[];
    final keywordHits = <int>[];

    for (final b in blocks) {
      final text = b.text;
      final strong = strongKeywords.allMatches(text).length;
      final secondary = secondaryKeywords.allMatches(text).length;
      final units = unitPattern.allMatches(text).length;
      final commas = ','.allMatches(text).length;

      final lineHeights = b.lines
          .map((l) => l.boundingBox.height)
          .where((h) => h > 0)
          .toList();
      final avgH = lineHeights.isEmpty
          ? medianLineH
          : lineHeights.reduce((a, c) => a + c) / lineHeights.length;

      var score = strong * 10 + secondary * 5;
      score += (units * 3).clamp(0, 12);
      if (b.lines.length >= 3) score += 4;
      if (commas >= 2) score += 6;
      if (strong == 0 && secondary == 0 && avgH > medianLineH * 2.2) {
        score -= 6; // Skip giant brand/marketing headline blocks.
      }
      if (text.trim().length < 4 && units == 0) {
        score -= 2;
      }

      scores.add(score);
      avgHeights.add(avgH);
      keywordHits.add(strong + secondary);
    }

    // Find the best anchor block.
    var bestIdx = 0;
    for (var i = 1; i < blocks.length; i++) {
      if (scores[i] > scores[bestIdx]) bestIdx = i;
    }

    final hasAnchor = scores[bestIdx] >= 5;
    final selected = <int>{bestIdx};
    Rect box = blocks[bestIdx].boundingBox;

    // Seed with other strong nearby anchor blocks (e.g. ingredients + nutrition table).
    if (hasAnchor) {
      for (var i = 0; i < blocks.length; i++) {
        if (i == bestIdx || scores[i] < 6) continue;
        final candidate = blocks[i].boundingBox;
        final expanded = box.inflate(medianLineH * 6.0);
        if (expanded.overlaps(candidate)) {
          selected.add(i);
          box = box.expandToInclude(candidate);
        }
      }
    }

    // Iteratively expand the ROI to capture adjacent table columns & wrapped lines.
    var changed = true;
    while (changed) {
      changed = false;
      final padX = (medianLineH * 3.8).clamp(48.0, 260.0);
      final padY = medianLineH * 2.4;
      final searchRect = Rect.fromLTRB(
        box.left - padX,
        box.top - padY,
        box.right + padX,
        box.bottom + padY,
      );

      for (var i = 0; i < blocks.length; i++) {
        if (selected.contains(i)) continue;
        final candidate = blocks[i].boundingBox;
        if (!searchRect.overlaps(candidate)) continue;

        // Exclude giant unrelated headlines unless they actually contain label keywords.
        if (keywordHits[i] == 0 && avgHeights[i] > medianLineH * 2.2) continue;

        // Require meaningful horizontal overlap or row alignment (same nutrition table row).
        final rowAligned = candidate.bottom >= box.top && candidate.top <= box.bottom;
        final colAligned =
            candidate.right >= box.left - padX * 0.5 &&
            candidate.left <= box.right + padX * 0.5;
        if (rowAligned || (colAligned && scores[i] >= 0)) {
          selected.add(i);
          box = box.expandToInclude(candidate);
          changed = true;
        }
      }
    }

    // Add gentle visual padding around the detected label box/table.
    final paddedBox = box.inflate(10);

    final focusedLines = <TextLine>[];
    final ignoredLines = <TextLine>[];
    for (var i = 0; i < blocks.length; i++) {
      for (final line in blocks[i].lines) {
        final r = line.boundingBox;
        if (selected.contains(i) || paddedBox.contains(r.center)) {
          focusedLines.add(line);
        } else {
          ignoredLines.add(line);
        }
      }
    }

    final focusedText = _linesToTableOrderedText(focusedLines, medianLineH);
    final ignoredText = _linesToTableOrderedText(ignoredLines, medianLineH);

    return _DetectedLabelRegion(
      focusedText: focusedText,
      ignoredText: ignoredText,
      labelBox: paddedBox,
      detected: hasAnchor,
      usedBlocks: selected.length,
      totalBlocks: blocks.length,
    );
  }

  String _extractLinesInsideBox(List<TextBlock> blocks, Rect box) {
    final inside = <TextLine>[];
    final heights = <double>[];
    for (final b in blocks) {
      for (final l in b.lines) {
        if (l.boundingBox.height > 0) heights.add(l.boundingBox.height);
        if (box.overlaps(l.boundingBox) || box.contains(l.boundingBox.center)) {
          inside.add(l);
        }
      }
    }
    heights.sort();
    final medianH = heights.isEmpty ? 24.0 : heights[heights.length ~/ 2];
    return _linesToTableOrderedText(inside, medianH);
  }

  /// Groups OCR lines into table rows (top-to-bottom, then left-to-right per row)
  /// and rejoins words split across wrapped hyphens.
  String _linesToTableOrderedText(List<TextLine> lines, double medianLineH) {
    if (lines.isEmpty) return '';
    final sorted = lines.toList()
      ..sort((a, b) => a.boundingBox.center.dy.compareTo(b.boundingBox.center.dy));

    final rowThreshold = medianLineH * 0.55;
    final rows = <List<TextLine>>[];
    for (final line in sorted) {
      if (rows.isEmpty ||
          (line.boundingBox.center.dy - rows.last.first.boundingBox.center.dy)
                  .abs() >
              rowThreshold) {
        rows.add([line]);
      } else {
        rows.last.add(line);
      }
    }

    final buffer = StringBuffer();
    for (final row in rows) {
      row.sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));
      final rowText = row.map((l) => l.text.trim()).where((t) => t.isNotEmpty).join('  ');
      if (rowText.isNotEmpty) buffer.writeln(rowText);
    }

    return buffer.toString().replaceAllMapped(
      RegExp(r'([A-Za-z])-\s*\n\s*([A-Za-z])'),
      (m) => '${m[1]}${m[2]}',
    ).trim();
  }

  /// Extracts the dedicated ingredients block from a packaged product label.
  String _extractIngredientsBlock(String text) {
    final startMatch = RegExp(
      r'(?:INGREDIENTS?|COMPOSITION|सामग्री)\s*[:\-]?\s*',
      caseSensitive: false,
    ).firstMatch(text);
    if (startMatch == null) return '';

    final afterStart = text.substring(startMatch.end);
    final stopMatch = RegExp(
      r'(?:^|\n|\.\s+)\s*(?:NUTRITION(?:AL)?\s*(?:INFORMATION|FACTS|VALUE)?|'
      r'ALLERGEN\s*(?:INFORMATION|ADVICE|STATEMENT)?|'
      r'CONTAINS\s*[:\-]|MAY\s+CONTAIN|'
      r'STORAGE|KEEP\s+IN|STORE\s+IN|DIRECTIONS|HOW\s+TO\s+USE|'
      r'BEST\s+BEFORE|USE\s+BY|EXP(?:IRY)?\.?\s*DATE|'
      r'MFG\.?\s*DATE|PACKED\s+(?:ON|BY)|MANUFACTURED\s+BY|MARKETED\s+BY|'
      r'M\.?R\.?P\.?|NET\s*(?:WT|WEIGHT|QTY|QUANTITY|CONTENT)|'
      r'FSSAI|LIC\.?\s*NO|BATCH\s*NO|CUSTOMER\s+CARE)',
      caseSensitive: false,
    ).firstMatch(afterStart);

    final segment =
        stopMatch != null ? afterStart.substring(0, stopMatch.start) : afterStart;
    final maxLen = segment.length > 900 ? 900 : segment.length;
    return segment
        .substring(0, maxLen)
        .replaceAll('\n', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'^[:\-.,\s]+'), '')
        .replaceFirst(RegExp(r'[\s.,;:]+$'), '')
        .trim();
  }

  /// Splits an extracted ingredient string cleanly, keeping parenthetical lists intact.
  List<String> _splitIngredients(String block) {
    if (block.trim().isEmpty) return const [];
    final items = <String>[];
    final current = StringBuffer();
    var depth = 0;

    for (var i = 0; i < block.length; i++) {
      final ch = block[i];
      if (ch == '(' || ch == '[') {
        depth++;
        current.write(ch);
      } else if ((ch == ')' || ch == ']') && depth > 0) {
        depth--;
        current.write(ch);
      } else if ((ch == ',' || ch == ';') && depth == 0) {
        final item = current.toString().trim();
        if (item.length >= 2) items.add(item);
        current.clear();
      } else {
        current.write(ch);
      }
    }
    final last = current.toString().trim();
    if (last.length >= 2) items.add(last);
    return items;
  }

  /// Extracts allergen declarations ("Allergen advice:", "Contains:", "May contain:").
  String _extractAllergenAdvice(String text) {
    final matches = RegExp(
      r'(?:ALLERGEN\s*(?:INFORMATION|ADVICE|STATEMENT)|MAY\s+CONTAINS?|CONTAINS)\s*[:\-]?\s*([^\n]{3,140})',
      caseSensitive: false,
    ).allMatches(text);
    final lines = <String>{};
    for (final m in matches) {
      final line = m.group(0)?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
      if (line.isNotEmpty) lines.add(line);
    }
    return lines.join('\n');
  }

  /// Extracts common numeric nutrition rows printed on product labels.
  Map<String, String> _extractNutritionFacts(String text) {
    final facts = <String, String>{};
    void find(String label, String pattern, String unit) {
      final m = RegExp(pattern, caseSensitive: false).firstMatch(text);
      if (m != null && m.group(1) != null) {
        facts[label] = '${m.group(1)} $unit';
      }
    }

    find('Energy', r'\bENERGY\b[^0-9]{0,18}(\d+(?:\.\d+)?)\s*(?:KCAL|CAL)', 'kcal');
    find('Protein', r'\bPROTEINS?\b[^0-9]{0,15}(\d+(?:\.\d+)?)\s*G\b', 'g');
    find('Carbs', r'\bCARBOHYDRATES?\b[^0-9]{0,15}(\d+(?:\.\d+)?)\s*G\b', 'g');
    find('Total Sugars', r'\b(?:TOTAL\s+)?SUGARS?\b[^0-9]{0,15}(\d+(?:\.\d+)?)\s*G\b', 'g');
    find('Added Sugars', r'\bADDED\s+SUGARS?\b[^0-9]{0,15}(\d+(?:\.\d+)?)\s*G\b', 'g');
    find('Total Fat', r'\b(?:TOTAL\s+)?FAT\b[^0-9]{0,15}(\d+(?:\.\d+)?)\s*G\b', 'g');
    find('Saturated Fat', r'\bSATURATED\s+FAT(?:TY\s+ACIDS?)?\b[^0-9]{0,15}(\d+(?:\.\d+)?)\s*G\b', 'g');
    find('Trans Fat', r'\bTRANS\s+FAT(?:TY\s+ACIDS?)?\b[^0-9]{0,15}(\d+(?:\.\d+)?)\s*G\b', 'g');
    find('Sodium', r'\bSODIUM\b[^0-9]{0,15}(\d+(?:\.\d+)?)\s*MG\b', 'mg');
    find('Salt', r'\bSALT\b[^0-9]{0,15}(\d+(?:\.\d+)?)\s*G\b', 'g');
    return facts;
  }

  /// Strips negation phrases ("gluten-free", "no added sugar", "0g trans fat") to cut false flags.
  String _stripNegations(String lower) {
    return lower
        .replaceAll(
          RegExp(
            r'\b(?:gluten|sugar|dairy|lactose|milk|nut|nuts|peanut|peanuts|egg|eggs|soy|soya|wheat|salt|sodium|trans\s*fat|cholesterol|allergen)[\s\-]*free\b',
          ),
          ' ',
        )
        .replaceAll(
          RegExp(r'\b(?:no|zero|without|free\s+from|0\s*g|0\s*%)\s+(?:added\s+)?(?:sugar|sugars|salt|sodium|trans\s*fat|gluten|dairy|milk|lactose|nuts?|peanuts?|egg|soy)\b'),
          ' ',
        );
  }

  ({SafetyEvaluation evaluation, Set<String> flagged}) _evaluateLabelForUser({
    required String rawText,
    required String ingredientsText,
    required List<String> ingredientsList,
    required String allergenAdvice,
    required Map<String, String> nutritionFacts,
  }) {
    // Prefer dedicated ingredients + allergen declarations for accuracy; fallback to full text.
    final source = (ingredientsText.isNotEmpty || allergenAdvice.isNotEmpty)
        ? '$ingredientsText $allergenAdvice'
        : rawText;
    final sanitized = _stripNegations(source.toLowerCase());
    final name = _userName.trim();
    final prefix = name.isNotEmpty ? '$name, t' : 'T';
    final flagged = <String>{};

    void markMatchingItems(List<String> terms) {
      for (final item in ingredientsList) {
        final itemLower = _stripNegations(item.toLowerCase());
        if (BarcodeScannerScreen.matchesAnyTerm(itemLower, terms)) {
          flagged.add(item);
        }
      }
    }

    // 1. Direct allergy match -> UNSAFE
    final allergyTokens = BarcodeScannerScreen.cleanAllergyTokens(_userAllergies);
    final detectedAllergies = <String>{};
    for (final allergy in allergyTokens) {
      final synonyms = BarcodeScannerScreen.allergenSynonyms[allergy] ?? [allergy];
      if (BarcodeScannerScreen.matchesAnyTerm(sanitized, synonyms)) {
        detectedAllergies.add(allergy);
        markMatchingItems(synonyms);
      }
    }

    if (detectedAllergies.isNotEmpty) {
      final allergyText = detectedAllergies.join(', ');
      return (
        evaluation: SafetyEvaluation(
          level: SafetyLevel.unsafe,
          badgeTitle: 'NOT SAFE FOR YOU',
          message:
              '${prefix}his label lists $allergyText, which matches your allergy profile. Do not consume this.',
        ),
        flagged: flagged,
      );
    }

    // 2. Medical condition & diet conflicts -> UNSAFE
    final healthReasons = <String>[];
    final healthConditions = <String>[];

    double? numFact(String key) {
      final val = nutritionFacts[key];
      if (val == null) return null;
      return BarcodeScannerScreen.parseMetricNumber(val);
    }

    final sugarVal = numFact('Added Sugars') ?? numFact('Total Sugars');
    final sodiumMg = numFact('Sodium');
    final saltG = numFact('Salt');
    final satFatG = numFact('Saturated Fat');

    if (BarcodeScannerScreen.isHighBloodPressure(_userBloodPressure)) {
      const saltTerms = ['salt', 'sodium', 'salted', 'msg', 'monosodium'];
      final highByNum = (sodiumMg != null && sodiumMg > 300) || (saltG != null && saltG > 0.75);
      final highByText = BarcodeScannerScreen.matchesAnyTerm(sanitized, saltTerms);
      if (highByNum || highByText) {
        healthReasons.add(highByNum ? 'high sodium/salt' : 'sodium/salt ingredients');
        healthConditions.add('high blood pressure');
        markMatchingItems(saltTerms);
      }
    }

    if (BarcodeScannerScreen.isHighCholesterol(_userCholesterol)) {
      const fatTerms = [
        'saturated fat', 'palm oil', 'butter', 'ghee', 'lard', 'trans fat', 'hydrogenated',
      ];
      final highByNum = satFatG != null && satFatG > 3.0;
      final highByText = BarcodeScannerScreen.matchesAnyTerm(sanitized, fatTerms);
      if (highByNum || highByText) {
        healthReasons.add(highByNum ? 'high saturated fat' : 'saturated fat ingredients');
        healthConditions.add('high cholesterol');
        markMatchingItems(fatTerms);
      }
    }

    if (BarcodeScannerScreen.isHighBloodSugar(_userSugarLevel)) {
      const sugarTerms = [
        'sugar', 'syrup', 'glucose', 'sucrose', 'fructose', 'sweetener', 'dextrose', 'jaggery', 'maltose',
      ];
      final highByNum = sugarVal != null && sugarVal > 5.0;
      final highByText = BarcodeScannerScreen.matchesAnyTerm(sanitized, sugarTerms);
      if (highByNum || highByText) {
        healthReasons.add(highByNum ? 'high sugar content' : 'added sugar ingredients');
        healthConditions.add('diabetes / high sugar');
        markMatchingItems(sugarTerms);
      }
    }

    final diet = _userDiet.toLowerCase().trim();
    if (diet.contains('vegan')) {
      const nonVegan = [
        'milk', 'dairy', 'butter', 'cheese', 'whey', 'egg', 'eggs',
        'meat', 'chicken', 'fish', 'gelatin', 'gelatine', 'honey',
      ];
      final found = nonVegan
          .where((item) => BarcodeScannerScreen.containsWholeTerm(sanitized, item))
          .toList();
      if (found.isNotEmpty) {
        healthReasons.add('non-vegan ingredients (${found.take(2).join(', ')})');
        healthConditions.add('a vegan diet');
        markMatchingItems(nonVegan);
      }
    } else if (diet.contains('veg') && !diet.contains('non')) {
      const nonVeg = [
        'meat', 'chicken', 'pork', 'beef', 'bacon', 'fish', 'gelatin', 'gelatine', 'carmine',
      ];
      final found = nonVeg
          .where((item) => BarcodeScannerScreen.containsWholeTerm(sanitized, item))
          .toList();
      if (found.isNotEmpty) {
        healthReasons.add('non-vegetarian ingredients (${found.take(2).join(', ')})');
        healthConditions.add('a vegetarian diet');
        markMatchingItems(nonVeg);
      }
    }

    if (healthReasons.isNotEmpty) {
      return (
        evaluation: SafetyEvaluation(
          level: SafetyLevel.unsafe,
          badgeTitle: 'NOT SAFE FOR YOU',
          message:
              '${prefix}his label shows ${healthReasons.join(' and ')} relevant to your ${healthConditions.join(' and ')}.',
        ),
        flagged: flagged,
      );
    }

    // 3. Moderate numeric nutrition warnings -> CAUTION
    final warnings = <String>[];
    if (sugarVal != null && sugarVal > 12.0) warnings.add('high sugar (${sugarVal.toStringAsFixed(1)} g)');
    if (sodiumMg != null && sodiumMg > 500) {
      warnings.add('high sodium (${sodiumMg.toStringAsFixed(0)} mg)');
    } else if (saltG != null && saltG > 1.2) {
      warnings.add('high salt (${saltG.toStringAsFixed(2)} g)');
    }
    if (satFatG != null && satFatG > 4.0) warnings.add('high saturated fat (${satFatG.toStringAsFixed(1)} g)');

    if (warnings.isNotEmpty) {
      return (
        evaluation: SafetyEvaluation(
          level: SafetyLevel.caution,
          badgeTitle: 'TRY TO AVOID',
          message: '${prefix}his product contains ${warnings.join(' and ')}. Consume sparingly.',
        ),
        flagged: flagged,
      );
    }

    return (
      evaluation: SafetyEvaluation(
        level: SafetyLevel.safe,
        badgeTitle: 'LOOKS SAFE FOR YOU',
        message: ingredientsText.isNotEmpty
            ? '${prefix}he detected ingredients show no conflicts with your saved profile.'
            : '${prefix}his label shows no conflicts with your profile. Scan the ingredients box directly for best accuracy.',
      ),
      flagged: flagged,
    );
  }

  ScanResult _analyse(
    String text, {
    String ignoredText = '',
    bool labelBoxDetected = true,
    int usedBlocks = 0,
    int totalBlocks = 0,
    String? imagePath,
    Rect? labelBox,
    Size? imageSize,
  }) {
    final lines = text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final mrp = RegExp(
      r'(?:MRP|M\.R\.P\.|MAXIMUM RETAIL PRICE|RETAIL PRICE)\s*[:\-]?\s*(?:RS\.?|₹|INR)?\s*[\d,]+(?:\.\d{1,2})?',
      caseSensitive: false,
    ).firstMatch(text);
    final qty = RegExp(
      r'\b(?:NET\s*(?:QUANTITY|QTY|WT|WEIGHT|CONTENTS?)|QUANTITY)\s*[:\-]?\s*(\d+(?:\.\d+)?\s*(?:KG|G|GM|GRAMS?|MG|ML|LIT(?:RE|ER)S?|L|PCS?|PIECES?))\b|\b(\d+(?:\.\d+)?\s*(?:KG|G|GM|GRAMS?|MG|ML|LIT(?:RE|ER)S?|PCS?|PIECES?))\b',
      caseSensitive: false,
    ).firstMatch(text);
    final man = RegExp(
      r'(?:MANUFACTURED BY|MANUFACTURER|MFG\.?\s*BY|PACKED BY|PACKER|MARKETED BY)',
      caseSensitive: false,
    ).firstMatch(text);
    final date = RegExp(
      r'(?:MFG\.?\s*DATE|MANUFACTURING DATE|PACKED ON|PKD\.?\s*ON|BEST BEFORE|USE BY|EXP(?:IRY)?\.?\s*DATE|DATE OF EXPIRY)',
      caseSensitive: false,
    ).firstMatch(text);

    final ingredientsText = _extractIngredientsBlock(text);
    final ingredientsList = _splitIngredients(ingredientsText);
    final allergenAdvice = _extractAllergenAdvice(text);
    final nutritionFacts = _extractNutritionFacts(text);

    var name = 'Not confidently detected';
    for (final line in lines.take(6)) {
      final u = line.toUpperCase();
      if (line.length >= 3 &&
          !['MRP', 'PRICE', 'MANUFACT', 'PACKED', 'NET', 'INGREDIENT', 'NUTRITION', 'ALLERGEN', 'FSSAI', 'CONTAINS']
              .any(u.contains)) {
        name = line;
        break;
      }
    }

    final found = <String>[];
    final missing = <String>[];
    void check(bool yes, String label) => (yes ? found : missing).add(label);
    check(ingredientsText.isNotEmpty, 'Ingredients list');
    check(allergenAdvice.isNotEmpty, 'Allergen advice');
    check(qty != null, 'Net Quantity');
    check(mrp != null, 'MRP / Price');
    check(date != null, 'Date / Expiry');
    check(man != null, 'Manufacturer');

    String contextSnippet(RegExpMatch? m) {
      if (m == null) return '';
      final end = (m.start + 100 < text.length) ? m.start + 100 : text.length;
      return text.substring(m.start, end).replaceAll('\n', ', ').trim();
    }

    final qtyText = qty?.group(1) ?? qty?.group(2) ?? qty?.group(0) ?? '';
    final screened = _evaluateLabelForUser(
      rawText: text,
      ingredientsText: ingredientsText,
      ingredientsList: ingredientsList,
      allergenAdvice: allergenAdvice,
      nutritionFacts: nutritionFacts,
    );

    return ScanResult(
      rawText: text,
      ignoredText: ignoredText,
      productName: name,
      mrp: mrp?.group(0) ?? '',
      quantity: qtyText.trim(),
      manufacturer: contextSnippet(man),
      dateInfo: contextSnippet(date),
      ingredientsText: ingredientsText,
      ingredientsList: ingredientsList,
      allergenAdvice: allergenAdvice,
      nutritionFacts: nutritionFacts,
      flaggedIngredients: screened.flagged,
      found: found,
      missing: missing,
      evaluation: screened.evaluation,
      labelBoxDetected: labelBoxDetected,
      usedBlocks: usedBlocks,
      totalBlocks: totalBlocks,
      imagePath: imagePath,
      labelBox: labelBox,
      imageSize: imageSize,
    );
  }

  Future<void> _openBarcodeScanner() async {
    final profile = {
      'name': _userName,
      'age': _userAge,
      'height': _userHeight,
      'weight': _userWeight,
      'allergies': _userAllergies,
      'bloodPressure': _userBloodPressure,
      'cholesterol': _userCholesterol,
      'sugarLevel': _userSugarLevel,
      'diet': _userDiet,
    };

    // Pause home voice listener while BarcodeScannerScreen uses its own mic.
    _inBarcodeScreen = true;
    if (_speech.isListening) {
      await _speech.stop();
      if (mounted) setState(() => _isListening = false);
    }

    await _say('Barcode scanner is opening. Point your camera at the barcode on the package.');
    if (!mounted) {
      _inBarcodeScreen = false;
      return;
    }

    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => BarcodeScannerScreen(
          language: _language,
          speak: _say,
          userProfile: profile,
        ),
      ),
    );

    _inBarcodeScreen = false;
    if (_voiceLoopActive && mounted) {
      setState(() => _status = 'Voice control ON — listening for commands...');
      _scheduleVoiceRestart(delayMs: 600);
    }
  }

  Future<void> _voiceCommand() async {
    if (!_voiceOn) {
      await _say('Voice commands are turned off in settings.');
      return;
    }
    if (!_speechReady) {
      await _initSpeech();
      if (!_speechReady) {
        if (mounted) {
          setState(() => _status = 'Microphone / speech recognition unavailable.');
        }
        await _buzz(300);
        return;
      }
    }

    if (_voiceLoopActive) {
      await _stopVoiceControl(announce: false);
      return;
    }

    // Stop any current TTS so we immediately listen without speaking commands aloud.
    _ttsWatchdog?.cancel();
    await _tts.stop();
    _speechLocale =
        await BarcodeScannerScreen.resolveSpeechLocale(_speech, _language);

    if (!mounted) return;
    setState(() {
      _isSpeaking = false;
      _voiceLoopActive = true;
      _lastHeard = '';
      _lastAction = '';
      _soundLevel = 0.0;
      _status = 'Listening ($_language)...';
    });
    await _buzz(60);
    await _startListeningLoop();
  }

  Future<void> _stopVoiceControl({bool announce = false}) async {
    _voiceLoopActive = false;
    _restartScheduled = false;
    _pendingWords = '';
    await _speech.stop();
    if (mounted) {
      setState(() {
        _isListening = false;
        _soundLevel = 0.0;
        _lastAction = '';
        _status = 'Voice control turned off.';
      });
    }
    await _buzz(150);
    if (announce) {
      await _say('Voice control turned off.');
    }
  }

  void _recordAction(String label) {
    if (mounted) {
      setState(() => _lastAction = label);
    }
  }

  Future<void> _handleCommand(String c) async {
    const matches = BarcodeScannerScreen.matchesAnyPhrase;

    if (matches(c, const [
      'stop voice', 'voice off', 'stop listening', 'exit voice', 'turn off voice',
      'वॉइस बंद', 'सुनना बंद', 'आवाज बंद',
      'ভয়েস বন্ধ', 'শোনা বন্ধ',
    ])) {
      await _stopVoiceControl(announce: false);
    } else if (matches(c, const [
      'stop talking', 'quiet', 'mute', 'silence', 'stop speaking',
      'चुप', 'रुको', 'रुक', 'शांत', 'बोलना बंद',
      'চুপ', 'থামো', 'থাম', 'কথা বন্ধ',
    ])) {
      _recordAction('Stopped talking');
      await _stopTalking();
    } else if (matches(c, const [
      'close', 'back', 'exit', 'dismiss',
      'वापस', 'पीछे', 'बंद करो',
      'পিছনে', 'ফিরে', 'বন্ধ করো',
    ])) {
      if (_sheetOpen && mounted) {
        _recordAction('Closed popup');
        Navigator.pop(context);
      }
    } else if (matches(c, const [
      'barcode', 'qr', 'बारकोड', 'क्यूआर', 'বারকোড', 'কিউআর',
    ])) {
      _recordAction('Scan barcode');
      await _openBarcodeScanner();
    } else if (matches(c, const [
      'gallery', 'upload', 'choose image', 'pick photo', 'galeri',
      'गैलरी', 'अपलोड', 'तस्वीर', 'গ্যালারি', 'আপলোড', 'ছবি',
    ])) {
      _recordAction('Open gallery');
      await _scan(ImageSource.gallery);
    } else if (matches(c, const [
      'scan label', 'scan product', 'scan', 'camera', 'label', 'photo', 'product',
      'स्कैन', 'लेबल', 'प्रोडक्ट', 'कैमरा', 'फोटो', 'फ़ोटो',
      'স্ক্যান', 'লেবেল', 'প্রোডাক্ট', 'ক্যামেরা', 'পণ্য',
    ])) {
      _recordAction('Scan label');
      await _scan(ImageSource.camera);
    } else if (matches(c, const [
      'repeat', 'again', 'read', 'speak', 'dobara', 'phir se',
      'दोहरा', 'दोबारा', 'फिर से', 'रिपीट', 'पढ़', 'बोलो',
      'আবার', 'পড়ো', 'পড়', 'রিপিট', 'বলো',
    ])) {
      _recordAction('Read result');
      await _say(_result?.spoken ?? 'There is no result to repeat.');
    } else if (matches(c, const [
      'ingredient', 'samagri', 'सामग्री', 'इंग्रेडिएंट', 'উপাদান', 'ইনগ্রিডিয়েন্ট',
    ])) {
      _recordAction('Ingredients');
      if (_result == null) {
        await _say('Scan a product label first.');
      } else if (_result!.ingredientsText.isEmpty && _result!.allergenAdvice.isEmpty) {
        await _say('No ingredients list was detected on this label.');
      } else {
        final parts = <String>[
          if (_result!.ingredientsText.isNotEmpty) 'Ingredients: ${_result!.ingredientsText}.',
          if (_result!.allergenAdvice.isNotEmpty) _result!.allergenAdvice,
        ];
        await _say(parts.join(' '));
      }
    } else if (matches(c, const [
      'price', 'mrp', 'cost', 'rate', 'kimat', 'daam',
      'कीमत', 'दाम', 'प्राइस', 'एमआरपी', 'रेट',
      'দাম', 'মূল্য', 'প্রাইস', 'এমআরপি',
    ])) {
      _recordAction('Price / MRP');
      await _say(_result == null
          ? 'Scan a product first.'
          : 'Price: ${_result!.mrp.isEmpty ? "not detected" : _result!.mrp}.');
    } else if (matches(c, const [
      'quantity', 'weight', 'matra', 'wajan', 'pariman', 'ojon',
      'मात्रा', 'वजन', 'क्वांटिटी', 'পরিমাণ', 'ওজন',
    ])) {
      _recordAction('Quantity');
      await _say(_result == null
          ? 'Scan a product first.'
          : 'Quantity: ${_result!.quantity.isEmpty ? "not detected" : _result!.quantity}.');
    } else if (matches(c, const [
      'warning', 'missing', 'chetavni', 'चेतावनी', 'वार्निंग', 'कमी', 'সতর্ক', 'ওয়ার্নিং',
    ])) {
      _recordAction('Warnings');
      await _say(_result == null
          ? 'Scan a product first.'
          : (_result!.missing.isEmpty
              ? 'No basic screening fields missing.'
              : 'Not detected: ${_result!.missing.join(", ")}'));
    } else if (matches(c, const [
      'profile', 'allergy', 'allergies', 'health', 'प्रोफ़ाइल', 'प्रोफाइल', 'एलर्जी', 'स्वास्थ्य', 'প্রোফাইল', 'অ্যালার্জি', 'স্বাস্থ্য',
    ])) {
      _recordAction('Health profile');
      _showProfileDialog();
    } else if (matches(c, const [
      'history', 'recent', 'previous', 'हिस्ट्री', 'इतिहास', 'पुराना', 'पिछला', 'হিস্ট্রি', 'ইতিহাস', 'আগের',
    ])) {
      _recordAction('Scan history');
      _showHistory();
    } else if (matches(c, const [
      'setting', 'language', 'bhasha', 'सेटिंग', 'भाषा', 'সেটিং', 'ভাষা',
    ])) {
      _recordAction('Settings');
      _showSettings();
    } else if (matches(c, const [
      'help', 'command', 'madad', 'मदद', 'हेल्प', 'कमांड', 'সাহায্য', 'হেল্প', 'কমান্ড',
    ])) {
      _recordAction('Help');
      await _say(
        'Say scan label, scan barcode, gallery, repeat, quantity, price, ingredients, profile, history, settings, close, or stop voice.',
      );
    } else {
      if (mounted) {
        setState(() => _status = 'Heard "$c" — try a listed command.');
      }
    }
  }

  bool get _hasHealthProfile =>
      _userName.trim().isNotEmpty ||
      _userAllergies.trim().isNotEmpty ||
      _userBloodPressure.trim().isNotEmpty ||
      _userCholesterol.trim().isNotEmpty ||
      _userSugarLevel.trim().isNotEmpty ||
      _userDiet.trim().isNotEmpty;

  List<String> get _activeProfileTags {
    final tags = <String>[];
    if (_userAllergies.trim().isNotEmpty) {
      tags.addAll(
        _userAllergies
            .split(RegExp(r'[,;]'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .take(3)
            .map((e) => 'No $e'),
      );
    }
    if (_userBloodPressure.trim().isNotEmpty) {
      final bpParsed = BarcodeScannerScreen.parseBloodPressure(_userBloodPressure);
      final bpStatus = BarcodeScannerScreen.bloodPressureStatus(_userBloodPressure);
      if (bpParsed != null) {
        tags.add('BP ${bpParsed.systolic}/${bpParsed.diastolic}');
      } else if (bpStatus == 'High') {
        tags.add('High BP');
      }
    }
    if (_userCholesterol.trim().isNotEmpty) {
      final cholVal = BarcodeScannerScreen.parseMetricNumber(_userCholesterol);
      final cholStatus = BarcodeScannerScreen.cholesterolStatus(_userCholesterol);
      if (cholVal != null) {
        tags.add('Chol ${cholVal % 1 == 0 ? cholVal.toInt() : cholVal.toStringAsFixed(1)}');
      } else if (cholStatus == 'High' || cholStatus == 'Borderline High') {
        tags.add('High Chol.');
      }
    }
    if (_userSugarLevel.trim().isNotEmpty) {
      final sugarVal = BarcodeScannerScreen.parseMetricNumber(_userSugarLevel);
      final sugarStatus = BarcodeScannerScreen.bloodSugarStatus(_userSugarLevel);
      if (sugarVal != null) {
        tags.add('Sugar ${sugarVal % 1 == 0 ? sugarVal.toInt() : sugarVal.toStringAsFixed(1)}');
      } else if (sugarStatus == 'High / Diabetic') {
        tags.add('Diabetes');
      }
    }
    if (_userDiet.trim().isNotEmpty && _userDiet.toLowerCase() != 'none') {
      tags.add(_userDiet.trim());
    }
    return tags;
  }

  void _showProfileDialog() {
    if (_sheetOpen) return;
    _sheetOpen = true;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ProfileSheet(
        initialName: _userName,
        initialAge: _userAge,
        initialHeight: _userHeight,
        initialWeight: _userWeight,
        initialAllergies: _userAllergies,
        initialBloodPressure: _userBloodPressure,
        initialCholesterol: _userCholesterol,
        initialSugarLevel: _userSugarLevel,
        initialDiet: _userDiet,
        onSave: (data) async {
          setState(() {
            _userName = data['name'] ?? '';
            _userAge = data['age'] ?? '';
            _userHeight = data['height'] ?? '';
            _userWeight = data['weight'] ?? '';
            _userAllergies = data['allergies'] ?? '';
            _userBloodPressure = data['bloodPressure'] ?? '';
            _userCholesterol = data['cholesterol'] ?? '';
            _userSugarLevel = data['sugarLevel'] ?? '';
            _userDiet = data['diet'] ?? '';
          });
          await _savePrefs();
          await _say('User profile saved successfully. Ready for personalized scanning.');
        },
      ),
    ).whenComplete(() => _sheetOpen = false);
    if (!_voiceLoopActive) _say('User health profile screen opened.');
  }

  void _showHistory() {
    if (_sheetOpen) return;
    _sheetOpen = true;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.62,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Scan History',
                      style: Theme.of(ctx)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  if (_history.isEmpty)
                    Expanded(
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.history_rounded,
                                size: 48, color: scheme.outline),
                            const SizedBox(height: 10),
                            Text('No scans in this session yet.',
                                style: TextStyle(color: scheme.onSurfaceVariant)),
                          ],
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.separated(
                        itemCount: _history.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final item = _history[i];
                          final unsafe =
                              item.evaluation.level == SafetyLevel.unsafe;
                          return Semantics(
                            button: true,
                            label:
                                'Scan ${i + 1}: ${item.productName}. ${item.evaluation.badgeTitle}. Activate to view and hear.',
                            child: Card(
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: unsafe
                                      ? Colors.red.shade100
                                      : Colors.green.shade100,
                                  child: Icon(
                                    unsafe
                                        ? Icons.warning_amber_rounded
                                        : Icons.check_circle_outline,
                                    color: unsafe
                                        ? Colors.red.shade800
                                        : Colors.green.shade800,
                                  ),
                                ),
                                title: Text(item.productName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                subtitle: Text(item.mrp.isEmpty
                                    ? item.evaluation.badgeTitle
                                    : '${item.mrp} • ${item.evaluation.badgeTitle}'),
                                trailing: const Icon(Icons.chevron_right_rounded),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  setState(() => _result = item);
                                  _say(item.spoken);
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    ).whenComplete(() => _sheetOpen = false);
    if (!_voiceLoopActive) _say('Scan history opened.');
  }

  void _showSettings() {
    if (_sheetOpen) return;
    _sheetOpen = true;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final scheme = Theme.of(ctx).colorScheme;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Accessibility & Language',
                      style: Theme.of(ctx)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: _language,
                    decoration: const InputDecoration(
                      labelText: 'Spoken language',
                      prefixIcon: Icon(Icons.translate_rounded),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'English', child: Text('English')),
                      DropdownMenuItem(value: 'Hindi', child: Text('Hindi (हिन्दी)')),
                      DropdownMenuItem(value: 'Bengali', child: Text('Bengali (বাংলা)')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        _setLanguage(v);
                        refresh(() {});
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Column(
                      children: [
                        SwitchListTile(
                          title: const Text('Text-to-speech',
                              style: TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: const Text('Read results and prompts aloud'),
                          value: _ttsOn,
                          onChanged: (v) async {
                            setState(() => _ttsOn = v);
                            refresh(() {});
                            await _savePrefs();
                            if (v) _say('Text to speech enabled.');
                          },
                        ),
                        const Divider(height: 1, indent: 16, endIndent: 16),
                        SwitchListTile(
                          title: const Text('Voice commands',
                              style: TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: const Text('Control scans hands-free'),
                          value: _voiceOn,
                          onChanged: (v) async {
                            setState(() => _voiceOn = v);
                            refresh(() {});
                            await _savePrefs();
                            _say(v
                                ? 'Voice commands enabled.'
                                : 'Voice commands disabled.');
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Hindi and Bengali speech depend on the voice packs installed on your device.',
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() => _sheetOpen = false);
  }

  Widget _buildHeroCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tags = _activeProfileTags;
    final greeting = _userName.trim().isNotEmpty
        ? 'Hello, ${_userName.trim()}'
        : 'PackSureAI Ready';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0B5D6B), Color(0xFF147D8A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0B5D6B).withOpacity(0.22),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    greeting,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Change spoken language, currently $_language',
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: _showSettings,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white.withOpacity(0.25)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.translate_rounded,
                            color: Colors.white, size: 15),
                        const SizedBox(width: 5),
                        Text(
                          _language,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                _isSpeaking
                    ? Icons.graphic_eq_rounded
                    : Icons.record_voice_over_rounded,
                color: Colors.white.withOpacity(0.92),
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _status,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.92),
                    fontSize: 14.5,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (tags.isEmpty)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _showProfileDialog,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_circle_outline_rounded,
                            color: Colors.white, size: 16),
                        SizedBox(width: 6),
                        Text(
                          'Set up Health Profile for allergy alerts',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                ...tags.map(
                  (t) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      t,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _showProfileDialog,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.surface.withOpacity(0.95),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Edit',
                      style: TextStyle(
                        color: scheme.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPrimaryActionTile({
    required String title,
    required String subtitle,
    required String semanticHint,
    required IconData icon,
    required VoidCallback? onTap,
    required bool accent,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final bg = accent ? scheme.primary : scheme.secondaryContainer;
    final fg = accent ? scheme.onPrimary : scheme.onSecondaryContainer;

    return Semantics(
      button: true,
      label: title,
      hint: semanticHint,
      enabled: onTap != null,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: fg.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: fg, size: 28),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  style: TextStyle(
                    color: fg,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: fg.withOpacity(0.82),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultSafetyBanner(SafetyEvaluation eval) {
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

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border, width: 1.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: border, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  eval.badgeTitle,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  eval.message,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailTile(IconData icon, String label, String value) {
    final scheme = Theme.of(context).colorScheme;
    final empty = value.trim().isEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withOpacity(0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: scheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  empty ? 'Not detected' : value,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: empty ? scheme.outline : scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ttsWatchdog?.cancel();
    _voiceLoopActive = false;
    _recognizer.close();
    _devanagariRecognizer?.close();
    _translator?.close();
    _tts.stop();
    _speech.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = _result;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.verified_user_rounded,
                  color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            const Text('PackSureAI'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Scan history',
            onPressed: _showHistory,
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: 'Accessibility settings',
            onPressed: _showSettings,
            icon: const Icon(Icons.tune_rounded),
          ),
          IconButton(
            tooltip: 'User health profile',
            onPressed: _showProfileDialog,
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.person_outline_rounded),
                if (!_hasHealthProfile)
                  Positioned(
                    right: -1,
                    top: -1,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: Colors.orange.shade600,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            _buildHeroCard(context),
            const SizedBox(height: 18),

            // Primary Scan Grid
            Row(
              children: [
                Expanded(
                  child: _buildPrimaryActionTile(
                    title: 'Scan Label',
                    subtitle: 'Ingredients & quantity',
                    semanticHint: 'Opens the camera to photograph the ingredients and quantity on a product label.',
                    icon: Icons.document_scanner_rounded,
                    onTap: _busy ? null : () => _scan(ImageSource.camera),
                    accent: true,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildPrimaryActionTile(
                    title: 'Scan Barcode',
                    subtitle: 'Voice-guided lookup',
                    semanticHint: 'Opens the voice-guided barcode scanner.',
                    icon: Icons.qr_code_scanner_rounded,
                    onTap: _busy ? null : _openBarcodeScanner,
                    accent: false,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Secondary actions
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Upload product photo from gallery',
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : () => _scan(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Gallery'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    button: true,
                    label: _voiceLoopActive
                        ? 'Stop continuous voice control'
                        : 'Start continuous voice control',
                    hint: 'Tap to toggle hands-free voice commands for the whole app.',
                    child: _voiceLoopActive
                        ? FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.red.shade700,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: _busy ? null : _voiceCommand,
                            icon: Icon(
                              _isListening ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                            ),
                            label: const Text('Voice ON'),
                          )
                        : OutlinedButton.icon(
                            onPressed: _busy ? null : _voiceCommand,
                            icon: const Icon(Icons.mic_rounded),
                            label: const Text('Voice'),
                          ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Live Voice Control indicator with sound-level pulse + last action badge
            if (_voiceLoopActive) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _isListening
                        ? Colors.red.shade400.withOpacity(0.5 + 0.5 * _soundLevel)
                        : Colors.red.shade200,
                    width: 1.4,
                  ),
                ),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      padding: EdgeInsets.all(5 + (_isListening ? _soundLevel * 4 : 0)),
                      decoration: BoxDecoration(
                        color: Colors.red.shade600.withOpacity(_isListening ? 0.18 + 0.22 * _soundLevel : 0.08),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _isListening ? Icons.mic_rounded : Icons.mic_none_rounded,
                        color: Colors.red.shade700,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _lastHeard.isEmpty
                                ? 'Listening ($_language)...'
                                : '"$_lastHeard"',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.red.shade900,
                            ),
                          ),
                          if (_lastAction.isNotEmpty)
                            Text(
                              'Ran: $_lastAction',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.green.shade800,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      _speechLocale,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.red.shade700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],

            // Expandable dropdown showing all accepted voice commands
            Card(
              clipBehavior: Clip.antiAlias,
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  leading: Icon(Icons.record_voice_over_rounded, color: scheme.primary),
                  title: const Text(
                    'Voice Commands List',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${_voiceCommands.length} commands • $_language ($_speechLocale)',
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                  children: _voiceCommands
                      .map(
                        (cmd) => ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          leading: Icon(cmd.icon, size: 20, color: scheme.primary),
                          title: Text(
                            cmd.phrase,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            cmd.description,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          trailing: Icon(
                            Icons.play_arrow_rounded,
                            size: 18,
                            color: scheme.outline,
                          ),
                          onTap: () => _handleCommand(cmd.action),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Unified audio bar (replaces duplicate Talk + Repeat buttons)
            Semantics(
              button: true,
              label: _isSpeaking ? 'Stop speaking' : 'Read result aloud',
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: _toggleTalking,
                icon: Icon(_isSpeaking
                    ? Icons.stop_circle_rounded
                    : Icons.volume_up_rounded),
                label: Text(
                  _isSpeaking
                      ? 'Stop Talking'
                      : (r != null ? 'Read Latest Result' : 'Repeat Voice Prompt'),
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),

            // Loading state
            if (_busy) ...[
              const SizedBox(height: 18),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      const CircularProgressIndicator(
                        semanticsLabel: 'Processing product image',
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          'Analyzing label text...',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],

            // OCR Result Card
            if (r != null) ...[
              const SizedBox(height: 22),
              Row(
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Latest Label Scan',
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => _say(r.spoken),
                    icon: const Icon(Icons.volume_up_rounded, size: 18),
                    label: const Text('Speak'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Detected Label Box / Table status badge
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: r.labelBoxDetected
                              ? Colors.teal.withOpacity(0.12)
                              : Colors.amber.withOpacity(0.16),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              r.labelBoxDetected
                                  ? Icons.crop_free_rounded
                                  : Icons.warning_amber_rounded,
                              size: 16,
                              color: r.labelBoxDetected
                                  ? Colors.teal.shade800
                                  : Colors.amber.shade900,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                r.labelBoxDetected
                                    ? 'Label box detected (${r.usedBlocks}/${r.totalBlocks} blocks extracted)'
                                    : 'Fallback region used — frame label box closer',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: r.labelBoxDetected
                                      ? Colors.teal.shade900
                                      : Colors.amber.shade900,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (r.imagePath != null &&
                          r.labelBox != null &&
                          r.imageSize != null) ...[
                        const SizedBox(height: 12),
                        _LabelBoxPreview(
                          imagePath: r.imagePath!,
                          labelBox: r.labelBox!,
                          imageSize: r.imageSize!,
                        ),
                      ],
                      const SizedBox(height: 12),
                      SelectableText(
                        r.productName,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                      ),
                      const SizedBox(height: 12),
                      _buildResultSafetyBanner(r.evaluation),
                      if (r.allergenAdvice.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.errorContainer.withOpacity(0.55),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: scheme.error.withOpacity(0.3),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.health_and_safety_outlined,
                                  size: 20, color: scheme.error),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  r.allergenAdvice,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onErrorContainer,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (r.ingredientsList.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Icon(Icons.list_alt_rounded,
                                size: 20, color: scheme.primary),
                            const SizedBox(width: 8),
                            Text(
                              'Detected Ingredients (${r.ingredientsList.length})',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: r.ingredientsList.map((item) {
                            final flagged = r.flaggedIngredients.contains(item);
                            return Chip(
                              avatar: flagged
                                  ? Icon(Icons.warning_rounded,
                                      size: 16, color: Colors.red.shade700)
                                  : null,
                              label: Text(
                                item,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: flagged
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: flagged
                                      ? Colors.red.shade900
                                      : scheme.onSurface,
                                ),
                              ),
                              backgroundColor: flagged
                                  ? Colors.red.shade50
                                  : scheme.surfaceContainerHighest
                                      .withOpacity(0.55),
                              side: BorderSide(
                                color: flagged
                                    ? Colors.red.shade300
                                    : Colors.transparent,
                              ),
                              visualDensity: VisualDensity.compact,
                            );
                          }).toList(),
                        ),
                      ],
                      if (r.nutritionFacts.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Icon(Icons.analytics_outlined,
                                size: 20, color: scheme.primary),
                            const SizedBox(width: 8),
                            Text(
                              'Label Nutrition Values',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: r.nutritionFacts.entries
                              .map(
                                (e) => Chip(
                                  label: Text(
                                    '${e.key}: ${e.value}',
                                    style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600),
                                  ),
                                  backgroundColor:
                                      scheme.primaryContainer.withOpacity(0.45),
                                  side: BorderSide.none,
                                  visualDensity: VisualDensity.compact,
                                ),
                              )
                              .toList(),
                        ),
                      ],
                      const SizedBox(height: 14),
                      _buildDetailTile(
                          Icons.scale_outlined, 'Net Quantity', r.quantity),
                      _buildDetailTile(
                          Icons.currency_rupee_rounded, 'MRP / Retail Price', r.mrp),
                      _buildDetailTile(
                          Icons.event_outlined, 'Date / Expiry Info', r.dateInfo),
                      _buildDetailTile(Icons.factory_outlined,
                          'Manufacturer / Packer', r.manufacturer),
                      const Divider(height: 24),
                      Text(
                        'Label Screening Check',
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ...r.found.map(
                            (s) => Chip(
                              avatar: Icon(Icons.check_circle_rounded,
                                  size: 16, color: Colors.green.shade700),
                              label: Text(s, style: const TextStyle(fontSize: 12.5)),
                              backgroundColor: Colors.green.withOpacity(0.1),
                              side: BorderSide.none,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                          ...r.missing.map(
                            (s) => Chip(
                              avatar: Icon(Icons.warning_amber_rounded,
                                  size: 16, color: Colors.amber.shade800),
                              label: Text(s, style: const TextStyle(fontSize: 12.5)),
                              backgroundColor: Colors.amber.withOpacity(0.14),
                              side: BorderSide.none,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Theme(
                        data: Theme.of(context)
                            .copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: const Text(
                            'View extracted label box text',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest.withOpacity(0.45),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: SelectableText(
                                r.rawText,
                                style: const TextStyle(fontSize: 13.5, height: 1.4),
                              ),
                            ),
                            if (r.ignoredText.trim().isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Ignored outside label box:',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHighest.withOpacity(0.22),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: SelectableText(
                                  r.ignoredText,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],

            // Recent scans quick preview
            if (_history.length > 1) ...[
              const SizedBox(height: 20),
              Row(
                children: [
                  Text(
                    'Recent Scans',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _showHistory,
                    child: const Text('View all'),
                  ),
                ],
              ),
              ..._history.skip(1).take(2).map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          leading: Icon(
                            item.evaluation.level == SafetyLevel.unsafe
                                ? Icons.warning_amber_rounded
                                : Icons.check_circle_outline,
                            color: item.evaluation.level == SafetyLevel.unsafe
                                ? Colors.red.shade700
                                : Colors.green.shade700,
                          ),
                          title: Text(item.productName,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(item.evaluation.badgeTitle),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () {
                            setState(() => _result = item);
                            _say(item.spoken);
                          },
                        ),
                      ),
                    ),
                  ),
            ],

            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withOpacity(0.45),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded,
                      size: 18, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Prototype disclaimer: PackSureAI uses OCR and open databases for basic screening only. Always verify critical label and allergen details manually.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                        height: 1.35,
                      ),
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
}

class _ProfileSheet extends StatefulWidget {
  final String initialName;
  final String initialAge;
  final String initialHeight;
  final String initialWeight;
  final String initialAllergies;
  final String initialBloodPressure;
  final String initialCholesterol;
  final String initialSugarLevel;
  final String initialDiet;
  final Future<void> Function(Map<String, String>) onSave;

  const _ProfileSheet({
    required this.initialName,
    required this.initialAge,
    required this.initialHeight,
    required this.initialWeight,
    required this.initialAllergies,
    required this.initialBloodPressure,
    required this.initialCholesterol,
    required this.initialSugarLevel,
    required this.initialDiet,
    required this.onSave,
  });

  @override
  State<_ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends State<_ProfileSheet> {
  static const _commonAllergens = [
    'Peanuts',
    'Dairy',
    'Gluten',
    'Soy',
    'Eggs',
    'Tree Nuts',
    'Shellfish',
    'Sesame',
  ];

  late final TextEditingController _name;
  late final TextEditingController _age;
  late final TextEditingController _height;
  late final TextEditingController _weight;
  late final TextEditingController _allergies;
  late final TextEditingController _bpSystolic;
  late final TextEditingController _bpDiastolic;
  late final TextEditingController _cholesterol;
  late final TextEditingController _sugar;

  late String _diet;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName);
    _age = TextEditingController(text: widget.initialAge);
    _height = TextEditingController(text: widget.initialHeight);
    _weight = TextEditingController(text: widget.initialWeight);
    _allergies = TextEditingController(text: widget.initialAllergies);

    final parsedBp = BarcodeScannerScreen.parseBloodPressure(widget.initialBloodPressure);
    final singleBp = parsedBp == null
        ? BarcodeScannerScreen.parseMetricNumber(widget.initialBloodPressure)
        : null;
    _bpSystolic = TextEditingController(
      text: parsedBp != null
          ? parsedBp.systolic.toString()
          : (singleBp != null ? singleBp.round().toString() : ''),
    );
    _bpDiastolic = TextEditingController(
      text: parsedBp != null ? parsedBp.diastolic.toString() : '',
    );

    final cholNum = BarcodeScannerScreen.parseMetricNumber(widget.initialCholesterol);
    _cholesterol = TextEditingController(
      text: cholNum != null
          ? (cholNum % 1 == 0 ? cholNum.toInt().toString() : cholNum.toString())
          : '',
    );

    final sugarNum = BarcodeScannerScreen.parseMetricNumber(widget.initialSugarLevel);
    _sugar = TextEditingController(
      text: sugarNum != null
          ? (sugarNum % 1 == 0 ? sugarNum.toInt().toString() : sugarNum.toString())
          : '',
    );

    _diet = _normalizeDiet(widget.initialDiet);
  }

  String _composeBpValue() {
    final sys = _bpSystolic.text.trim();
    final dia = _bpDiastolic.text.trim();
    if (sys.isNotEmpty && dia.isNotEmpty) return '$sys/$dia';
    if (sys.isNotEmpty) return sys;
    if (dia.isNotEmpty) return dia;
    return '';
  }

  Widget _statusHint(String status) {
    if (status.isEmpty) return const SizedBox.shrink();
    final Color color;
    if (status.contains('High')) {
      color = Colors.red.shade700;
    } else if (status.contains('Elevated') || status.contains('Borderline')) {
      color = Colors.amber.shade800;
    } else {
      color = Colors.green.shade700;
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4, left: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 8, color: color),
          const SizedBox(width: 6),
          Text(
            'Status: $status',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }

  String _normalizeDiet(String raw) {
    final lower = raw.toLowerCase().trim();
    if (lower.contains('vegan')) return 'Vegan';
    if (lower.contains('veg') && !lower.contains('non')) return 'Vegetarian';
    return 'None';
  }

  void _toggleAllergenChip(String allergen) {
    final tokens = _allergies.text
        .split(RegExp(r'[,;]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final idx = tokens.indexWhere((e) => e.toLowerCase() == allergen.toLowerCase());
    if (idx >= 0) {
      tokens.removeAt(idx);
    } else {
      tokens.add(allergen.toLowerCase());
    }
    setState(() {
      _allergies.text = tokens.join(', ');
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _age.dispose();
    _height.dispose();
    _weight.dispose();
    _allergies.dispose();
    _bpSystolic.dispose();
    _bpDiastolic.dispose();
    _cholesterol.dispose();
    _sugar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentTokens = _allergies.text
        .toLowerCase()
        .split(RegExp(r'[,;]'))
        .map((e) => e.trim())
        .toSet();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          left: 20,
          right: 20,
          top: 4,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Health Profile',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                'Used locally on your device for personalized allergy & nutrition checks.',
                style: TextStyle(
                  fontSize: 13.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Your Name',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _age,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Age'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _height,
                      decoration: const InputDecoration(labelText: 'Height (cm)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _weight,
                      decoration: const InputDecoration(labelText: 'Weight (kg)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Health Conditions',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _bpSystolic,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'BP Systolic',
                        hintText: '120',
                        suffixText: 'mmHg',
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text('/', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _bpDiastolic,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'BP Diastolic',
                        hintText: '80',
                        suffixText: 'mmHg',
                      ),
                    ),
                  ),
                ],
              ),
              _statusHint(BarcodeScannerScreen.bloodPressureStatus(_composeBpValue())),
              const SizedBox(height: 12),
              TextField(
                controller: _cholesterol,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Total Cholesterol',
                  hintText: 'e.g. 180',
                  suffixText: 'mg/dL',
                ),
              ),
              _statusHint(BarcodeScannerScreen.cholesterolStatus(_cholesterol.text)),
              const SizedBox(height: 12),
              TextField(
                controller: _sugar,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Blood Sugar (Fasting)',
                  hintText: 'e.g. 95',
                  suffixText: 'mg/dL',
                ),
              ),
              _statusHint(BarcodeScannerScreen.bloodSugarStatus(_sugar.text)),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _diet,
                decoration: const InputDecoration(labelText: 'Dietary Preference'),
                items: const [
                  DropdownMenuItem(value: 'None', child: Text('No restriction')),
                  DropdownMenuItem(value: 'Vegetarian', child: Text('Vegetarian')),
                  DropdownMenuItem(value: 'Vegan', child: Text('Vegan')),
                ],
                onChanged: (v) => setState(() => _diet = v ?? 'None'),
              ),
              const SizedBox(height: 16),
              Text('Quick-Add Allergies',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _commonAllergens.map((a) {
                  final selected = currentTokens.contains(a.toLowerCase());
                  return FilterChip(
                    label: Text(a),
                    selected: selected,
                    onSelected: (_) => _toggleAllergenChip(a),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _allergies,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Allergies (comma separated)',
                  hintText: 'e.g. peanuts, dairy, gluten',
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () async {
                  final data = {
                    'name': _name.text.trim(),
                    'age': _age.text.trim(),
                    'height': _height.text.trim(),
                    'weight': _weight.text.trim(),
                    'allergies': _allergies.text.trim(),
                    'bloodPressure': _composeBpValue(),
                    'cholesterol': _cholesterol.text.trim(),
                    'sugarLevel': _sugar.text.trim(),
                    'diet': _diet == 'None' ? '' : _diet,
                  };
                  Navigator.pop(context);
                  await widget.onSave(data);
                },
                icon: const Icon(Icons.save_rounded),
                label: const Text('Save Profile'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LabelBoxPreview extends StatelessWidget {
  final String imagePath;
  final Rect labelBox;
  final Size imageSize;

  const _LabelBoxPreview({
    required this.imagePath,
    required this.labelBox,
    required this.imageSize,
  });

  @override
  Widget build(BuildContext context) {
    final file = File(imagePath);
    if (!file.existsSync()) return const SizedBox.shrink();

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        color: Colors.black12,
        height: 210,
        width: double.infinity,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Stack(
              fit: StackFit.expand,
              children: [
                Image.file(
                  file,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
                IgnorePointer(
                  child: CustomPaint(
                    painter: _LabelBoxPainter(
                      labelBox: labelBox,
                      imageSize: imageSize,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LabelBoxPainter extends CustomPainter {
  final Rect labelBox;
  final Size imageSize;

  const _LabelBoxPainter({
    required this.labelBox,
    required this.imageSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (imageSize.width <= 0 || imageSize.height <= 0) return;

    final fitted = applyBoxFit(BoxFit.contain, imageSize, size);
    final destRect = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & size,
    );

    final scaleX = destRect.width / imageSize.width;
    final scaleY = destRect.height / imageSize.height;

    final mapped = Rect.fromLTRB(
      (destRect.left + labelBox.left * scaleX).clamp(destRect.left, destRect.right),
      (destRect.top + labelBox.top * scaleY).clamp(destRect.top, destRect.bottom),
      (destRect.left + labelBox.right * scaleX).clamp(destRect.left, destRect.right),
      (destRect.top + labelBox.bottom * scaleY).clamp(destRect.top, destRect.bottom),
    );

    // Lightly dim everything outside the detected label box/table.
    final dimPaint = Paint()..color = Colors.black.withOpacity(0.38);
    final outer = Path()..addRect(destRect);
    final inner = Path()
      ..addRRect(RRect.fromRectAndRadius(mapped, const Radius.circular(8)));
    canvas.drawPath(
      Path.combine(PathOperation.difference, outer, inner),
      dimPaint,
    );

    // Crisp teal-cyan outline around the detected label box.
    final stroke = Paint()
      ..color = const Color(0xFF00E5FF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6;
    canvas.drawRRect(
      RRect.fromRectAndRadius(mapped, const Radius.circular(8)),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _LabelBoxPainter oldDelegate) =>
      oldDelegate.labelBox != labelBox || oldDelegate.imageSize != imageSize;
}
