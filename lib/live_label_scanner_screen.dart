import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:vibration/vibration.dart';

class LiveLabelScannerScreen extends StatefulWidget {
  final String language;
  final Future<void> Function(String) speak;

  const LiveLabelScannerScreen({
    super.key,
    required this.language,
    required this.speak,
  });

  /// Shared OCR-tolerant strong label/table anchor patterns (handles partial/blurry live frames).
  static final RegExp strongLabelPattern = RegExp(
    r'ingred\w*|composit\w*|nutrit\w*|allerg\w*|contain\w*|serving\s*size|'
    r'per\s*100|energ\w*|protei\w*|carbohyd\w*|sugar\w*|sodiu\w*|saturat\w*|'
    r'trans\s*fat|cholest\w*|\bkcal\b|\brda\b|\bgda\b|\bfacts\b|सामग्री|উপাদান',
    caseSensitive: false,
  );

  /// Secondary label metadata anchors.
  static final RegExp secondaryLabelPattern = RegExp(
    r'm\.?r\.?p|net\s*(?:wt|qty|weig|cont)|best\s*bef\w*|use\s*by|expir\w*|'
    r'\bexp\b|\bmfg\b|\bpkd\b|manufactur\w*|packed\s*by|marketed\s*by|'
    r'fssai|batch|lic\.?\s*no|\bsalt\b|rs\.?|₹',
    caseSensitive: false,
  );

  /// Numeric nutrition/quantity unit pattern (e.g. "22.5 g", "340 mg", "420 kcal", "15%").
  static final RegExp nutritionUnitPattern = RegExp(
    r'\d+(?:\.\d+)?\s*(?:kcal|cal|gm|g|mg|ml|kg|%)',
    caseSensitive: false,
  );

  /// On-device AI label/table box scoring over ML Kit OCR blocks.
  static ({Rect? box, int score, int usedBlocks, int totalBlocks, bool detected})
      detectLabelBox(RecognizedText ocr) {
    final blocks = ocr.blocks;
    if (blocks.isEmpty) {
      return (box: null, score: 0, usedBlocks: 0, totalBlocks: 0, detected: false);
    }

    final scores = <int>[];
    var totalStrong = 0;
    var totalSecondary = 0;
    var totalUnits = 0;
    var totalLines = 0;

    for (final b in blocks) {
      final text = b.text;
      final strong = strongLabelPattern.allMatches(text).length;
      final secondary = secondaryLabelPattern.allMatches(text).length;
      final units = nutritionUnitPattern.allMatches(text).length;
      final commas = ','.allMatches(text).length;

      totalStrong += strong;
      totalSecondary += secondary;
      totalUnits += units;
      totalLines += b.lines.length;

      var score = strong * 8 + secondary * 4;
      score += (units * 2).clamp(0, 12);
      if (b.lines.length >= 3) score += 3;
      if (commas >= 2) score += 5;
      scores.add(score);
    }

    var bestIdx = 0;
    for (var i = 1; i < blocks.length; i++) {
      if (scores[i] > scores[bestIdx]) bestIdx = i;
    }

    final bestScore = scores[bestIdx];
    final denseTable = totalLines >= 4 && (totalUnits >= 2 || totalSecondary >= 1);
    final detected =
        bestScore >= 6 || totalStrong >= 1 || (totalSecondary >= 2) || denseTable;

    if (!detected) {
      return (
        box: null,
        score: bestScore,
        usedBlocks: 0,
        totalBlocks: blocks.length,
        detected: false,
      );
    }

    // Build bounding box around anchor & nearby label/table blocks.
    var box = blocks[bestIdx].boundingBox;
    var used = 1;
    final expandRect = box.inflate(180);
    for (var i = 0; i < blocks.length; i++) {
      if (i == bestIdx) continue;
      if (scores[i] >= 3 && expandRect.overlaps(blocks[i].boundingBox)) {
        box = box.expandToInclude(blocks[i].boundingBox);
        used++;
      }
    }

    // Return combined frame score so strong frames auto-capture quickly.
    final frameScore = (bestScore + totalStrong * 4 + totalSecondary * 2).clamp(0, 99);
    return (
      box: box.inflate(12),
      score: frameScore,
      usedBlocks: used,
      totalBlocks: blocks.length,
      detected: true,
    );
  }

  @override
  State<LiveLabelScannerScreen> createState() => _LiveLabelScannerScreenState();
}

class _LiveLabelScannerScreenState extends State<LiveLabelScannerScreen>
    with WidgetsBindingObserver {
  final TextRecognizer _recognizer =
      TextRecognizer(script: TextRecognitionScript.latin);

  CameraController? _controller;
  CameraDescription? _camera;
  bool _initializing = true;
  bool _processingFrame = false;
  bool _captured = false;
  bool _torchOn = false;
  bool _labelVisible = false;
  bool _usingFallbackSnapshots = false;
  String? _error;

  Rect? _liveBox;
  Size? _frameSize;
  int _consecutiveHits = 0;
  int _streamErrors = 0;
  int _framesProcessed = 0;
  int _lastBlockCount = 0;
  int _lastScore = 0;

  double _minZoom = 1.0;
  double _maxZoom = 1.0;
  double _currentZoom = 1.0;
  Offset? _focusPoint;
  Timer? _focusRingTimer;

  DateTime _lastCheck = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _guidanceTimer;
  Timer? _fallbackWatchdog;
  Timer? _snapshotTimer;
  int _guidanceIndex = 0;

  String _statusMessage = 'Point at the ingredients or nutrition table.';

  static const List<String> _notDetectedPrompts = [
    'Label not detected. Move the camera slightly or flip the product.',
    'Still searching for the ingredients or nutrition table. Slowly rotate the package.',
    'No label in view. Flip the product to the back side and hold steady.',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!mounted) return;
        setState(() {
          _initializing = false;
          _error = 'No camera found on this device.';
        });
        await widget.speak('No camera found on this device.');
        return;
      }

      _camera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final ctrl = CameraController(
        _camera!,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      _controller = ctrl;
      await ctrl.initialize();

      // Enable continuous autofocus & auto-exposure for tiny printed labels.
      try {
        await ctrl.setFocusMode(FocusMode.auto);
        await ctrl.setExposureMode(ExposureMode.auto);
      } catch (_) {}

      try {
        _minZoom = await ctrl.getMinZoomLevel();
        _maxZoom = await ctrl.getMaxZoomLevel();
        _currentZoom = _minZoom;
      } catch (_) {}

      if (!mounted) return;
      setState(() => _initializing = false);

      await widget.speak(
        'Label scanner active. Point the camera at the ingredients or nutrition table.',
      );

      _startGuidanceTimer();
      await _startLiveDetection(ctrl);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _error = 'Could not open camera. Check camera permission and try again.';
      });
      await widget.speak('Could not open camera. Check camera permission.');
    }
  }

  Future<void> _startLiveDetection(CameraController ctrl) async {
    try {
      await ctrl.startImageStream(_onCameraFrame);
      // If a device's CameraX stream never delivers a usable frame, auto-switch to snapshot mode.
      _fallbackWatchdog?.cancel();
      _fallbackWatchdog = Timer(const Duration(milliseconds: 2800), () {
        if (mounted &&
            !_captured &&
            !_usingFallbackSnapshots &&
            _framesProcessed == 0) {
          _switchToSnapshotFallback();
        }
      });
    } catch (_) {
      _switchToSnapshotFallback();
    }
  }

  Future<void> _switchToSnapshotFallback() async {
    if (_usingFallbackSnapshots || _captured || !mounted) return;
    _usingFallbackSnapshots = true;
    final ctrl = _controller;
    if (ctrl != null && ctrl.value.isStreamingImages) {
      try {
        await ctrl.stopImageStream();
      } catch (_) {}
    }

    _snapshotTimer?.cancel();
    _snapshotTimer = Timer.periodic(const Duration(milliseconds: 1600), (_) async {
      if (!mounted || _captured || _processingFrame) return;
      final c = _controller;
      if (c == null || !c.value.isInitialized) return;
      _processingFrame = true;
      File? tempFile;
      try {
        final shot = await c.takePicture();
        tempFile = File(shot.path);
        final ocr = await _recognizer.processImage(InputImage.fromFilePath(shot.path));
        if (!mounted || _captured) return;

        final bytes = await tempFile.readAsBytes();
        final decoded = await decodeImageFromList(bytes);
        final size = Size(decoded.width.toDouble(), decoded.height.toDouble());
        decoded.dispose();

        final result = LiveLabelScannerScreen.detectLabelBox(ocr);
        _lastBlockCount = ocr.blocks.length;
        _lastScore = result.score;

        if (result.detected && result.box != null) {
          _guidanceTimer?.cancel();
          _snapshotTimer?.cancel();
          _captured = true;
          setState(() {
            _labelVisible = true;
            _liveBox = result.box;
            _frameSize = size;
            _statusMessage = 'Label detected! Extracting text...';
          });
          await _buzz(150);
          await widget.speak('Label detected. Extracting text.');
          if (mounted) Navigator.pop<String>(context, shot.path);
          tempFile = null; // Keep photo for main.dart extraction.
        } else {
          if (mounted) {
            setState(() {
              _labelVisible = false;
              _liveBox = null;
            });
          }
        }
      } catch (_) {
      } finally {
        if (tempFile != null && tempFile.existsSync()) {
          try {
            tempFile.deleteSync();
          } catch (_) {}
        }
        _processingFrame = false;
      }
    });
  }

  void _startGuidanceTimer() {
    _guidanceTimer?.cancel();
    _guidanceTimer = Timer.periodic(const Duration(milliseconds: 4800), (_) {
      if (!mounted || _captured || _labelVisible || _error != null) return;
      final prompt =
          _notDetectedPrompts[_guidanceIndex % _notDetectedPrompts.length];
      _guidanceIndex++;
      setState(() => _statusMessage = prompt);
      widget.speak(prompt);
    });
  }

  Future<void> _buzz(int ms) async {
    try {
      if (await Vibration.hasVibrator()) {
        await Vibration.vibrate(duration: ms);
      }
    } catch (_) {}
  }

  Future<void> _onCameraFrame(CameraImage image) async {
    if (_captured || _processingFrame || _camera == null || !mounted) return;

    final now = DateTime.now();
    if (now.difference(_lastCheck).inMilliseconds < 650) return;
    _lastCheck = now;
    _processingFrame = true;

    try {
      final inputImage = _buildInputImage(image, _camera!);
      if (inputImage == null) {
        _streamErrors++;
        if (_streamErrors >= 3) _switchToSnapshotFallback();
        return;
      }

      final ocr = await _recognizer.processImage(inputImage);
      _framesProcessed++;
      _streamErrors = 0;

      if (!mounted || _captured) return;

      final rotation = _camera!.sensorOrientation;
      final isRotated = rotation == 90 || rotation == 270;
      final previewW = isRotated ? image.height.toDouble() : image.width.toDouble();
      final previewH = isRotated ? image.width.toDouble() : image.height.toDouble();

      final result = LiveLabelScannerScreen.detectLabelBox(ocr);
      _lastBlockCount = ocr.blocks.length;
      _lastScore = result.score;

      if (result.detected && result.box != null) {
        _consecutiveHits++;
        if (mounted) {
          setState(() {
            _labelVisible = true;
            _liveBox = result.box;
            _frameSize = Size(previewW, previewH);
            _statusMessage = 'Label detected! Hold steady...';
          });
        }

        // Auto-capture on strong detection or 2 consecutive confirmed frames.
        if (result.score >= 10 || _consecutiveHits >= 2) {
          await _captureAndReturn(autoDetected: true);
        }
      } else {
        _consecutiveHits = 0;
        if (mounted) {
          setState(() {
            _labelVisible = false;
            _liveBox = null;
          });
        }
      }
    } catch (_) {
      _streamErrors++;
      if (_streamErrors >= 3) _switchToSnapshotFallback();
    } finally {
      _processingFrame = false;
    }
  }

  InputImage? _buildInputImage(CameraImage image, CameraDescription camera) {
    final rotation = InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    if (rotation == null) return null;

    if (Platform.isIOS) {
      if (image.planes.isEmpty) return null;
      final plane = image.planes.first;
      return InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: InputImageFormat.bgra8888,
          bytesPerRow: plane.bytesPerRow,
        ),
      );
    }

    // Android: handle direct NV21 (1 plane) or safe YUV_420_888 (3 planes) conversion.
    Uint8List? nv21Bytes;
    var bytesPerRow = image.width;

    if (image.planes.length == 1) {
      final p = image.planes.first;
      if (p.bytesPerRow == image.width) {
        nv21Bytes = p.bytes;
        bytesPerRow = p.bytesPerRow;
      } else {
        // Strip row padding so ML Kit reads NV21 tightly packed.
        final w = image.width;
        final h = image.height;
        final out = Uint8List(w * h + (w * h ~/ 2));
        final src = p.bytes;
        var dstOff = 0;
        for (var row = 0; row < h + h ~/ 2; row++) {
          final srcOff = row * p.bytesPerRow;
          if (srcOff + w <= src.length && dstOff + w <= out.length) {
            out.setRange(dstOff, dstOff + w, src, srcOff);
          }
          dstOff += w;
        }
        nv21Bytes = out;
        bytesPerRow = w;
      }
    } else if (image.planes.length == 3) {
      nv21Bytes = _convertYuv420ToNv21(image);
      bytesPerRow = image.width;
    }

    if (nv21Bytes == null || nv21Bytes.isEmpty) return null;

    return InputImage.fromBytes(
      bytes: nv21Bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: InputImageFormat.nv21,
        bytesPerRow: bytesPerRow,
      ),
    );
  }

  /// Safely converts 3-plane YUV_420_888 (respecting independent U & V strides) to packed NV21.
  Uint8List? _convertYuv420ToNv21(CameraImage image) {
    final width = image.width;
    final height = image.height;
    final yPlane = image.planes[0];
    final uPlane = image.planes[1];
    final vPlane = image.planes[2];

    final out = Uint8List(width * height + (width * height ~/ 2));
    var offset = 0;

    for (var row = 0; row < height; row++) {
      final rowStart = row * yPlane.bytesPerRow;
      if (rowStart + width > yPlane.bytes.length) return null;
      out.setRange(offset, offset + width, yPlane.bytes, rowStart);
      offset += width;
    }

    final uvHeight = height ~/ 2;
    final uvWidth = width ~/ 2;
    final uRowStride = uPlane.bytesPerRow;
    final vRowStride = vPlane.bytesPerRow;
    final uPixelStride = uPlane.bytesPerPixel ?? 1;
    final vPixelStride = vPlane.bytesPerPixel ?? 1;

    for (var row = 0; row < uvHeight; row++) {
      for (var col = 0; col < uvWidth; col++) {
        final vIdx = row * vRowStride + col * vPixelStride;
        final uIdx = row * uRowStride + col * uPixelStride;
        if (vIdx >= vPlane.bytes.length || uIdx >= uPlane.bytes.length) {
          return null;
        }
        out[offset++] = vPlane.bytes[vIdx];
        out[offset++] = uPlane.bytes[uIdx];
      }
    }
    return out;
  }

  Future<void> _setZoom(double value) async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final clamped = value.clamp(_minZoom, _maxZoom);
    try {
      await ctrl.setZoomLevel(clamped);
      if (mounted) setState(() => _currentZoom = clamped);
    } catch (_) {}
  }

  Future<void> _onTapToFocus(TapDownDetails details, BoxConstraints constraints) async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final rel = Offset(
      (details.localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0),
      (details.localPosition.dy / constraints.maxHeight).clamp(0.0, 1.0),
    );
    setState(() => _focusPoint = details.localPosition);
    _focusRingTimer?.cancel();
    _focusRingTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusPoint = null);
    });
    try {
      await ctrl.setFocusPoint(rel);
      await ctrl.setExposurePoint(rel);
    } catch (_) {}
  }

  Future<void> _captureAndReturn({bool autoDetected = false}) async {
    if (_captured || _controller == null || !_controller!.value.isInitialized) {
      return;
    }
    _captured = true;
    _guidanceTimer?.cancel();
    _fallbackWatchdog?.cancel();
    _snapshotTimer?.cancel();

    await _buzz(160);

    if (autoDetected) {
      await widget.speak('Label detected. Extracting text.');
    }

    try {
      if (_controller!.value.isStreamingImages) {
        await _controller!.stopImageStream();
      }
      final photo = await _controller!.takePicture();
      if (!mounted) return;
      Navigator.pop<String>(context, photo.path);
    } catch (_) {
      _captured = false;
      if (mounted) {
        setState(() => _statusMessage = 'Capture failed. Try again.');
        _startGuidanceTimer();
        if (!_usingFallbackSnapshots && _controller != null) {
          _startLiveDetection(_controller!);
        }
      }
    }
  }

  Future<void> _toggleTorch() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    try {
      final next = !_torchOn;
      await ctrl.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torchOn = next);
      await widget.speak(next ? 'Flashlight turned on.' : 'Flashlight turned off.');
    } catch (_) {
      await widget.speak('Flashlight is not available.');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    if (state == AppLifecycleState.paused) {
      _guidanceTimer?.cancel();
      _fallbackWatchdog?.cancel();
      _snapshotTimer?.cancel();
      if (ctrl.value.isStreamingImages) {
        ctrl.stopImageStream();
      }
    } else if (state == AppLifecycleState.resumed && !_captured) {
      _startGuidanceTimer();
      if (_usingFallbackSnapshots) {
        _switchToSnapshotFallback();
      } else if (!ctrl.value.isStreamingImages) {
        _startLiveDetection(ctrl);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _guidanceTimer?.cancel();
    _fallbackWatchdog?.cancel();
    _snapshotTimer?.cancel();
    _focusRingTimer?.cancel();
    final ctrl = _controller;
    if (ctrl != null) {
      if (ctrl.value.isStreamingImages) {
        ctrl.stopImageStream();
      }
      ctrl.dispose();
    }
    _recognizer.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('AI Label Scanner'),
        actions: [
          IconButton(
            tooltip: _torchOn ? 'Turn flashlight off' : 'Turn flashlight on',
            onPressed: _toggleTorch,
            icon: Icon(_torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded),
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
              ),
            )
          : (_initializing || ctrl == null || !ctrl.value.isInitialized)
              ? const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final previewSize = ctrl.value.previewSize;
                    // On Android portrait, camera previewSize is landscape (w > h).
                    final contentSize = previewSize != null
                        ? Size(previewSize.height, previewSize.width)
                        : Size(constraints.maxWidth, constraints.maxHeight);

                    return GestureDetector(
                      onTapDown: (d) => _onTapToFocus(d, constraints),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Aspect-accurate BoxFit.cover camera preview.
                          ClipRect(
                            child: OverflowBox(
                              alignment: Alignment.center,
                              child: FittedBox(
                                fit: BoxFit.cover,
                                child: SizedBox(
                                  width: contentSize.width,
                                  height: contentSize.height,
                                  child: CameraPreview(ctrl),
                                ),
                              ),
                            ),
                          ),
                          // Live bounding-box overlay scaled with the exact same BoxFit.cover math.
                          IgnorePointer(
                            child: CustomPaint(
                              painter: _LiveLabelOverlayPainter(
                                liveBox: _liveBox,
                                frameSize: _frameSize,
                                detected: _labelVisible,
                              ),
                            ),
                          ),
                          // Tap-to-focus ring.
                          if (_focusPoint != null)
                            Positioned(
                              left: _focusPoint!.dx - 28,
                              top: _focusPoint!.dy - 28,
                              child: IgnorePointer(
                                child: Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                        color: const Color(0xFF00E5FF), width: 2),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                            ),
                          // Top live status banner + compact AI readout.
                          Positioned(
                            left: 16,
                            right: 16,
                            top: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: _labelVisible
                                    ? const Color(0xFF0B5D6B).withOpacity(0.92)
                                    : Colors.black.withOpacity(0.72),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _labelVisible
                                      ? const Color(0xFF00E5FF)
                                      : Colors.white24,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    _labelVisible
                                        ? Icons.crop_free_rounded
                                        : Icons.search_rounded,
                                    color: _labelVisible
                                        ? const Color(0xFF00E5FF)
                                        : Colors.white,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _statusMessage,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _usingFallbackSnapshots
                                              ? 'Snapshot AI • $_lastBlockCount blocks • score $_lastScore'
                                              : 'Live AI • $_lastBlockCount blocks • score $_lastScore • Tap to focus',
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // Bottom zoom selector + Capture button.
                          Positioned(
                            left: 16,
                            right: 16,
                            bottom: 22,
                            child: SafeArea(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_maxZoom >= 1.5) ...[
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [1.0, 1.5, 2.0]
                                          .where((z) => z <= _maxZoom)
                                          .map((z) {
                                        final active =
                                            (_currentZoom - z).abs() < 0.2;
                                        return Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 5),
                                          child: ChoiceChip(
                                            label: Text(
                                              '${z == z.roundToDouble() ? z.toInt() : z}x',
                                              style: TextStyle(
                                                color: active
                                                    ? Colors.black
                                                    : Colors.white,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 12.5,
                                              ),
                                            ),
                                            selected: active,
                                            selectedColor:
                                                const Color(0xFF00E5FF),
                                            backgroundColor: Colors.black54,
                                            onSelected: (_) => _setZoom(z),
                                            visualDensity: VisualDensity.compact,
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                  Semantics(
                                    button: true,
                                    label: 'Capture label photo now',
                                    child: FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(0xFF0B5D6B),
                                        foregroundColor: Colors.white,
                                        minimumSize: const Size.fromHeight(54),
                                      ),
                                      onPressed: () => _captureAndReturn(
                                          autoDetected: false),
                                      icon: const Icon(Icons.camera_alt_rounded),
                                      label: const Text('Capture Now'),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}

class _LiveLabelOverlayPainter extends CustomPainter {
  final Rect? liveBox;
  final Size? frameSize;
  final bool detected;

  const _LiveLabelOverlayPainter({
    required this.liveBox,
    required this.frameSize,
    required this.detected,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final guide = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2 - 20),
      width: size.width * 0.84,
      height: size.height * 0.44,
    );

    if (detected && liveBox != null && frameSize != null && frameSize!.width > 0) {
      // Exact BoxFit.cover projection matching the CameraPreview scaling.
      final fitted = applyBoxFit(BoxFit.cover, frameSize!, size);
      final srcRect = Alignment.center.inscribe(
        fitted.source,
        Offset.zero & frameSize!,
      );
      final scaleX = size.width / srcRect.width;
      final scaleY = size.height / srcRect.height;

      final mapped = Rect.fromLTRB(
        ((liveBox!.left - srcRect.left) * scaleX).clamp(0.0, size.width),
        ((liveBox!.top - srcRect.top) * scaleY).clamp(0.0, size.height),
        ((liveBox!.right - srcRect.left) * scaleX).clamp(0.0, size.width),
        ((liveBox!.bottom - srcRect.top) * scaleY).clamp(0.0, size.height),
      );
      final paint = Paint()
        ..color = const Color(0xFF00E5FF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5;
      canvas.drawRRect(
        RRect.fromRectAndRadius(mapped, const Radius.circular(12)),
        paint,
      );
      return;
    }

    // Idle guide corners while waiting for AI label detection.
    final cornerPaint = Paint()
      ..color = Colors.white.withOpacity(0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    const len = 30.0;
    const r = 18.0;
    final path = Path()
      ..moveTo(guide.left, guide.top + len)
      ..lineTo(guide.left, guide.top + r)
      ..quadraticBezierTo(guide.left, guide.top, guide.left + r, guide.top)
      ..lineTo(guide.left + len, guide.top)
      ..moveTo(guide.right - len, guide.top)
      ..lineTo(guide.right - r, guide.top)
      ..quadraticBezierTo(guide.right, guide.top, guide.right, guide.top + r)
      ..lineTo(guide.right, guide.top + len)
      ..moveTo(guide.left, guide.bottom - len)
      ..lineTo(guide.left, guide.bottom - r)
      ..quadraticBezierTo(guide.left, guide.bottom, guide.left + r, guide.bottom)
      ..lineTo(guide.left + len, guide.bottom)
      ..moveTo(guide.right - len, guide.bottom)
      ..lineTo(guide.right - r, guide.bottom)
      ..quadraticBezierTo(guide.right, guide.bottom, guide.right, guide.bottom - r)
      ..lineTo(guide.right, guide.bottom - len);
    canvas.drawPath(path, cornerPaint);
  }

  @override
  bool shouldRepaint(covariant _LiveLabelOverlayPainter old) =>
      old.liveBox != liveBox ||
      old.frameSize != frameSize ||
      old.detected != detected;
}
