import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import '../core/design.dart';
import '../data/app_lock.dart';
import '../data/ocr_service.dart';

/// Result returned by [LiveReceiptScannerScreen] containing both the captured
/// receipt image file (ready to be saved as an encrypted expense attachment)
/// and the decoded on-device [OcrScanResult].
class LiveReceiptCapture {
  final String imagePath;
  final String filename;
  final String mimeType;
  final OcrScanResult ocr;

  const LiveReceiptCapture({
    required this.imagePath,
    required this.filename,
    required this.mimeType,
    required this.ocr,
  });
}

/// Full-screen in-app camera scanner that reads receipts live via on-device
/// ML Kit OCR, previews decoded fields in real time, automatically captures a
/// crisp still photo once all relevant expense contents stabilize, and returns
/// both the image (to save as an encrypted scan attachment) and structured OCR
/// values straight into [ExpenseForm].
///
/// Staying inside Flutter avoids leaving the app for an external camera
/// activity, preventing Android background kills and App Lock interruptions.
class LiveReceiptScannerScreen extends StatefulWidget {
  final bool autoScanDefault;
  const LiveReceiptScannerScreen({
    super.key,
    this.autoScanDefault = true,
  });

  @override
  State<LiveReceiptScannerScreen> createState() =>
      _LiveReceiptScannerScreenState();
}

class _LiveReceiptScannerScreenState extends State<LiveReceiptScannerScreen>
    with WidgetsBindingObserver {
  static const Map<DeviceOrientation, int> _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  CameraController? _controller;
  CameraDescription? _camera;
  TextRecognizer? _recognizer;
  final LiveReceiptStabilityTracker _tracker = LiveReceiptStabilityTracker();

  bool _initializing = true;
  String? _cameraError;
  bool _autoScanEnabled = true;
  bool _torchOn = false;
  bool _streaming = false;
  bool _processingFrame = false;
  bool _capturing = false;
  DateTime _lastFrameAt = DateTime.fromMillisecondsSinceEpoch(0);

  LiveScanSnapshot _snapshot = const LiveScanSnapshot(
    stage: LiveScanStage.searching,
    bestResult: null,
    stableFrames: 0,
    requiredFrames: 2,
    detectedFields: [],
    statusText: 'Point camera at receipt — reading live…',
  );

  @override
  void initState() {
    super.initState();
    _autoScanEnabled = widget.autoScanDefault;
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _teardownCameraSync();
    final rec = _recognizer;
    _recognizer = null;
    if (rec != null) {
      unawaited(rec.close().catchError((_) {}));
    }
    super.dispose();
  }

  void _teardownCameraSync() {
    final ctrl = _controller;
    _controller = null;
    _streaming = false;
    if (ctrl != null) {
      unawaited(() async {
        try {
          if (ctrl.value.isStreamingImages) {
            await ctrl.stopImageStream();
          }
        } catch (_) {}
        try {
          await ctrl.dispose();
        } catch (_) {}
      }());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _teardownCameraSync();
    } else if (state == AppLifecycleState.resumed && !_capturing) {
      _initCamera();
    }
  }

  Future<void> _initCamera() async {
    if (!mounted) return;
    setState(() {
      _initializing = true;
      _cameraError = null;
    });
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      setState(() {
        _initializing = false;
        _cameraError = 'Live camera scanning is available on mobile devices.';
      });
      return;
    }
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!mounted) return;
        setState(() {
          _initializing = false;
          _cameraError = 'No camera detected on this device.';
        });
        return;
      }
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      _camera = back;
      final ctrl = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      await ctrl.initialize();
      try {
        await ctrl.setFocusMode(FocusMode.auto);
      } catch (_) {}
      try {
        await ctrl.setFlashMode(FlashMode.off);
      } catch (_) {}
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      _recognizer ??= TextRecognizer(script: TextRecognitionScript.latin);
      _controller = ctrl;
      setState(() {
        _initializing = false;
        _torchOn = false;
      });
      await _startLiveStream();
    } on CameraException catch (e) {
      if (!mounted) return;
      final denied = e.code.toLowerCase().contains('access') ||
          e.code.toLowerCase().contains('permission');
      setState(() {
        _initializing = false;
        _cameraError = denied
            ? 'Camera permission is required for live receipt scanning. Grant permission or pick a receipt from Gallery.'
            : 'Camera unavailable (${e.description ?? e.code}).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _cameraError = 'Could not start camera: $e';
      });
    }
  }

  Future<void> _startLiveStream() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _streaming || _capturing) {
      return;
    }
    try {
      _streaming = true;
      await ctrl.startImageStream(_onCameraFrame);
    } catch (e) {
      _streaming = false;
      debugPrint('Live OCR image stream unavailable: $e');
    }
  }

  Future<void> _stopLiveStream() async {
    final ctrl = _controller;
    if (ctrl == null || !_streaming) return;
    _streaming = false;
    try {
      if (ctrl.value.isStreamingImages) {
        await ctrl.stopImageStream();
      }
    } catch (_) {}
  }

  void _onCameraFrame(CameraImage image) {
    if (_capturing || _processingFrame || !mounted) return;
    final now = DateTime.now();
    if (now.difference(_lastFrameAt).inMilliseconds < 420) return;
    _lastFrameAt = now;
    _processingFrame = true;
    unawaited(_analyzeFrame(image));
  }

  Future<void> _analyzeFrame(CameraImage image) async {
    try {
      final inputImage = _buildInputImage(image);
      if (inputImage == null || _capturing || !mounted) return;
      final frameResult = await OcrService.scanReceiptFromInputImage(
        inputImage,
        recognizer: _recognizer,
      );
      if (!mounted || _capturing) return;
      final snap = _tracker.ingest(frameResult);
      setState(() => _snapshot = snap);
      if (_autoScanEnabled && snap.shouldAutoCapture && !_capturing) {
        HapticFeedback.mediumImpact();
        await _captureAndFinish();
      }
    } catch (e) {
      debugPrint('Frame OCR error: $e');
    } finally {
      _processingFrame = false;
    }
  }

  InputImage? _buildInputImage(CameraImage image) {
    final ctrl = _controller;
    final cam = _camera;
    if (ctrl == null || cam == null) return null;

    final sensorOrientation = cam.sensorOrientation;
    InputImageRotation? rotation;
    if (Platform.isIOS) {
      rotation = InputImageRotationValue.fromRawValue(sensorOrientation);
    } else if (Platform.isAndroid) {
      var rotationCompensation = _orientations[ctrl.value.deviceOrientation];
      if (rotationCompensation == null) return null;
      if (cam.lensDirection == CameraLensDirection.front) {
        rotationCompensation = (sensorOrientation + rotationCompensation) % 360;
      } else {
        rotationCompensation =
            (sensorOrientation - rotationCompensation + 360) % 360;
      }
      rotation = InputImageRotationValue.fromRawValue(rotationCompensation);
    }
    if (rotation == null) return null;

    if (Platform.isAndroid) {
      if (image.format.group == ImageFormatGroup.nv21 &&
          image.planes.length == 1) {
        final plane = image.planes.first;
        return InputImage.fromBytes(
          bytes: plane.bytes,
          metadata: InputImageMetadata(
            size: Size(image.width.toDouble(), image.height.toDouble()),
            rotation: rotation,
            format: InputImageFormat.nv21,
            bytesPerRow: plane.bytesPerRow,
          ),
        );
      }
      // Fallback for devices delivering 3-plane YUV_420_888 instead of NV21.
      final nv21 = _yuv420ToNv21(image);
      if (nv21 == null) return null;
      return InputImage.fromBytes(
        bytes: nv21,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: InputImageFormat.nv21,
          bytesPerRow: image.width,
        ),
      );
    }

    if (Platform.isIOS && image.planes.isNotEmpty) {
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
    return null;
  }

  /// Packs 3-plane Android YUV_420_888 into contiguous NV21 bytes for ML Kit.
  static Uint8List? _yuv420ToNv21(CameraImage image) {
    if (image.planes.length < 3) return null;
    final width = image.width;
    final height = image.height;
    final ySize = width * height;
    final uvSize = ySize ~/ 2;
    final out = Uint8List(ySize + uvSize);

    final yPlane = image.planes[0];
    final uPlane = image.planes[1];
    final vPlane = image.planes[2];

    final yRowStride = yPlane.bytesPerRow;
    final yPixelStride = yPlane.bytesPerPixel ?? 1;
    var dst = 0;
    for (var row = 0; row < height; row++) {
      final rowStart = row * yRowStride;
      if (yPixelStride == 1) {
        out.setRange(dst, dst + width, yPlane.bytes, rowStart);
        dst += width;
      } else {
        for (var col = 0; col < width; col++) {
          out[dst++] = yPlane.bytes[rowStart + col * yPixelStride];
        }
      }
    }

    final uvHeight = height ~/ 2;
    final uvWidth = width ~/ 2;
    final uRowStride = uPlane.bytesPerRow;
    final vRowStride = vPlane.bytesPerRow;
    final uPixelStride = uPlane.bytesPerPixel ?? 1;
    final vPixelStride = vPlane.bytesPerPixel ?? 1;
    for (var row = 0; row < uvHeight; row++) {
      final uRow = row * uRowStride;
      final vRow = row * vRowStride;
      for (var col = 0; col < uvWidth; col++) {
        out[dst++] = vPlane.bytes[vRow + col * vPixelStride];
        out[dst++] = uPlane.bytes[uRow + col * uPixelStride];
      }
    }
    return out;
  }

  Future<void> _toggleTorch() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    try {
      final next = !_torchOn;
      await ctrl.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torchOn = next);
    } catch (_) {}
  }

  Future<void> _captureAndFinish() async {
    if (_capturing) return;
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    setState(() => _capturing = true);
    try {
      await _stopLiveStream();
      final photo = await ctrl.takePicture();
      if (_torchOn) {
        try {
          await ctrl.setFlashMode(FlashMode.off);
        } catch (_) {}
      }
      final highRes = await OcrService.scanReceipt(photo.path);
      final merged = OcrService.mergeResults(highRes, _tracker.bestResult);
      final stamp = DateTime.now();
      final defaultName =
          'receipt_${stamp.year}${stamp.month.toString().padLeft(2, '0')}${stamp.day.toString().padLeft(2, '0')}_${stamp.hour.toString().padLeft(2, '0')}${stamp.minute.toString().padLeft(2, '0')}${stamp.second.toString().padLeft(2, '0')}.jpg';
      final name = photo.name.trim().isNotEmpty ? photo.name.trim() : defaultName;
      final mime = guessMimeType(name) == 'application/octet-stream'
          ? 'image/jpeg'
          : guessMimeType(name);
      if (!mounted) return;
      Navigator.of(context).pop(LiveReceiptCapture(
        imagePath: photo.path,
        filename: name,
        mimeType: mime,
        ocr: merged,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _capturing = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Capture failed: $e')));
      await _startLiveStream();
    }
  }

  Future<void> _pickExternal(ImageSource source) async {
    if (_capturing) return;
    final appLock = AppLockScope.maybeOf(context);
    setState(() => _capturing = true);
    try {
      await _stopLiveStream();
      Future<XFile?> pick() =>
          ImagePicker().pickImage(source: source, imageQuality: 88);
      final shot = appLock != null
          ? await appLock.runWithExternalPicker(pick)
          : await pick();
      if (shot == null) {
        if (!mounted) return;
        setState(() => _capturing = false);
        await _startLiveStream();
        return;
      }
      final parsed = await OcrService.scanReceipt(shot.path);
      final mime = guessMimeType(shot.name) == 'application/octet-stream'
          ? 'image/jpeg'
          : guessMimeType(shot.name);
      if (!mounted) return;
      Navigator.of(context).pop(LiveReceiptCapture(
        imagePath: shot.path,
        filename: shot.name,
        mimeType: mime,
        ocr: parsed,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _capturing = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not read receipt: $e')));
      await _startLiveStream();
    }
  }

  @override
  Widget build(BuildContext context) {
    final stage = _snapshot.stage;
    final frameColor = switch (stage) {
      LiveScanStage.ready => LG.positive,
      LiveScanStage.stabilizing => LG.goldLight,
      LiveScanStage.reading => LG.gold,
      LiveScanStage.searching => LG.white.withValues(alpha: 0.72),
    };

    return Scaffold(
      backgroundColor: LG.navy,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Live camera preview or graceful fallback view
            if (_controller != null && _controller!.value.isInitialized)
              _CameraCoverPreview(controller: _controller!)
            else if (_initializing)
              const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: LG.gold),
                    SizedBox(height: 14),
                    Text(
                      'Starting live receipt scanner…',
                      style: TextStyle(color: LG.white, fontSize: 14),
                    ),
                  ],
                ),
              )
            else
              _CameraFallbackView(
                message: _cameraError ?? 'Camera unavailable.',
                onRetry: _initCamera,
                onSystemCamera: () => _pickExternal(ImageSource.camera),
                onGallery: () => _pickExternal(ImageSource.gallery),
              ),

            // Viewfinder reticle overlay (only when camera is live)
            if (_controller != null && _controller!.value.isInitialized)
              IgnorePointer(
                child: CustomPaint(
                  painter: _ScannerReticlePainter(borderColor: frameColor),
                ),
              ),

            // Top bar: Close, Auto-scan toggle, Torch, Gallery
            Positioned(
              top: 8,
              left: 12,
              right: 12,
              child: Row(
                children: [
                  _OverlayIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close scanner',
                    onPressed: _capturing ? null : () => Navigator.pop(context),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: _capturing
                        ? null
                        : () => setState(() {
                              _autoScanEnabled = !_autoScanEnabled;
                              _tracker.reset();
                            }),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: _autoScanEnabled
                            ? LG.navy.withValues(alpha: 0.82)
                            : LG.navy.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _autoScanEnabled
                              ? LG.gold
                              : LG.white.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _autoScanEnabled
                                ? Icons.auto_awesome_outlined
                                : Icons.pan_tool_alt_outlined,
                            size: 15,
                            color: _autoScanEnabled ? LG.goldLight : LG.white,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _autoScanEnabled ? 'Auto-scan ON' : 'Manual',
                            style: TextStyle(
                              color:
                                  _autoScanEnabled ? LG.goldLight : LG.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_controller != null && _controller!.value.isInitialized)
                    _OverlayIconButton(
                      icon: _torchOn
                          ? Icons.flash_on_rounded
                          : Icons.flash_off_rounded,
                      tooltip: _torchOn ? 'Turn flash off' : 'Turn flash on',
                      onPressed: _capturing ? null : _toggleTorch,
                    ),
                  const SizedBox(width: 8),
                  _OverlayIconButton(
                    icon: Icons.photo_library_outlined,
                    tooltip: 'Pick receipt from gallery',
                    onPressed: _capturing
                        ? null
                        : () => _pickExternal(ImageSource.gallery),
                  ),
                ],
              ),
            ),

            // Bottom live OCR reading HUD + manual shutter control
            if (_controller != null && _controller!.value.isInitialized)
              Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: BoxDecoration(
                    color: LG.navy.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: stage == LiveScanStage.ready
                          ? LG.positive
                          : LG.gold.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _capturing || stage == LiveScanStage.ready
                                ? Icons.check_circle_rounded
                                : Icons.document_scanner_outlined,
                            size: 18,
                            color: _capturing || stage == LiveScanStage.ready
                                ? LG.positive
                                : LG.goldLight,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _capturing
                                  ? 'Capturing crisp receipt & saving attachment…'
                                  : _snapshot.statusText,
                              style: const TextStyle(
                                color: LG.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (_capturing)
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: LG.goldLight,
                              ),
                            ),
                        ],
                      ),
                      if (_snapshot.detectedFields.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: LG.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: LG.white.withValues(alpha: 0.12)),
                          ),
                          child: Text(
                            _snapshot.detectedFields.join('  ·  '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: LG.goldLight,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              fontFeatures: LG.tabular,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: LG.white,
                                side: BorderSide(
                                    color: LG.white.withValues(alpha: 0.35)),
                                minimumSize: const Size.fromHeight(44),
                              ),
                              onPressed: _capturing
                                  ? null
                                  : () => _pickExternal(ImageSource.gallery),
                              icon: const Icon(Icons.photo_library_outlined,
                                  size: 17),
                              label: const Text('Gallery'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: LG.gold,
                                foregroundColor: LG.white,
                                minimumSize: const Size.fromHeight(44),
                              ),
                              onPressed: _capturing ? null : _captureAndFinish,
                              icon: const Icon(Icons.camera_alt_outlined,
                                  size: 18),
                              label: Text(
                                _capturing
                                    ? 'Saving scan…'
                                    : (_snapshot.bestResult != null &&
                                            _snapshot.bestResult!
                                                .hasExtractedFields)
                                        ? 'Capture & apply'
                                        : 'Capture receipt',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CameraCoverPreview extends StatelessWidget {
  final CameraController controller;
  const _CameraCoverPreview({required this.controller});

  @override
  Widget build(BuildContext context) {
    final previewSize = controller.value.previewSize;
    if (previewSize == null) {
      return Center(child: CameraPreview(controller));
    }
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: previewSize.height,
          height: previewSize.width,
          child: CameraPreview(controller),
        ),
      ),
    );
  }
}

class _OverlayIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  const _OverlayIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: LG.navy.withValues(alpha: 0.72),
        shape: const CircleBorder(),
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: Icon(icon, color: LG.white, size: 20),
        ),
      );
}

class _CameraFallbackView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onSystemCamera;
  final VoidCallback onGallery;

  const _CameraFallbackView({
    required this.message,
    required this.onRetry,
    required this.onSystemCamera,
    required this.onGallery,
  });

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.document_scanner_outlined,
                  color: LG.gold, size: 46),
              const SizedBox(height: 16),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: LG.white, fontSize: 14.5, height: 1.4),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: LG.gold,
                    foregroundColor: LG.white,
                  ),
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry live camera'),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: LG.white,
                        side: BorderSide(
                            color: LG.white.withValues(alpha: 0.4)),
                      ),
                      onPressed: onSystemCamera,
                      icon: const Icon(Icons.camera_alt_outlined, size: 17),
                      label: const Text('System camera'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: LG.white,
                        side: BorderSide(
                            color: LG.white.withValues(alpha: 0.4)),
                      ),
                      onPressed: onGallery,
                      icon: const Icon(Icons.photo_library_outlined, size: 17),
                      label: const Text('Gallery'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _ScannerReticlePainter extends CustomPainter {
  final Color borderColor;
  const _ScannerReticlePainter({required this.borderColor});

  @override
  void paint(Canvas canvas, Size size) {
    final horizontalInset = size.width * 0.08;
    final topInset = size.height * 0.14;
    final bottomInset = size.height * 0.30;
    final rect = Rect.fromLTRB(
      horizontalInset,
      topInset,
      size.width - horizontalInset,
      size.height - bottomInset,
    );

    // Subtle dark scrim outside the receipt frame
    final scrim = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(14)))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      scrim,
      Paint()..color = LG.navy.withValues(alpha: 0.45),
    );

    // Hairline border
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(14)),
      Paint()
        ..color = borderColor.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Branded corner brackets
    final corner = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    const len = 26.0;
    // Top-left
    canvas.drawLine(rect.topLeft + const Offset(0, len), rect.topLeft, corner);
    canvas.drawLine(rect.topLeft, rect.topLeft + const Offset(len, 0), corner);
    // Top-right
    canvas.drawLine(
        rect.topRight + const Offset(-len, 0), rect.topRight, corner);
    canvas.drawLine(
        rect.topRight, rect.topRight + const Offset(0, len), corner);
    // Bottom-left
    canvas.drawLine(
        rect.bottomLeft + const Offset(0, -len), rect.bottomLeft, corner);
    canvas.drawLine(
        rect.bottomLeft, rect.bottomLeft + const Offset(len, 0), corner);
    // Bottom-right
    canvas.drawLine(
        rect.bottomRight + const Offset(-len, 0), rect.bottomRight, corner);
    canvas.drawLine(
        rect.bottomRight, rect.bottomRight + const Offset(0, -len), corner);
  }

  @override
  bool shouldRepaint(covariant _ScannerReticlePainter oldDelegate) =>
      oldDelegate.borderColor != borderColor;
}
