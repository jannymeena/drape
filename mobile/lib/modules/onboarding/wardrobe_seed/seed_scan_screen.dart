import 'dart:async';
import 'dart:io' show Platform;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/providers/analytics_provider.dart';
import '../../../shared/services/analytics/analytics_events.dart';
import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../../wardrobe/image_compress.dart';
import '../../wardrobe/image_pick.dart';
import '../../wardrobe/models/scan_detection.dart';
import '../../wardrobe/models/wardrobe_item.dart';
import '../../wardrobe/wardrobe_service.dart';
import 'garment_check.dart';
import 'seed_flow.dart';
import 'seed_progress.dart';
import 'seed_ui.dart';
import 'seed_verify_sheet.dart';

/// An item the scanner added; popped back to the batch grid so it shows
/// there as a tile.
class SeedScanned {
  const SeedScanned({required this.item, required this.image, this.detection});

  final WardrobeItem item;
  final PickedImage image;
  final ScanDetection? detection;
}

enum _Phase { starting, access, unavailable, aiming, reading, found }

/// Live scan (Stitch `camera_scan_white_oxford_shirt_9_of_15`): an in-app
/// viewfinder that takes the shot itself once the camera holds still on a
/// garment (or on the shutter), reads it with **one** `POST
/// /wardrobe/scan-item`, and offers "Add this item" / "Not right? Change".
///
/// Frames are only inspected on-device — mean brightness for the low-light
/// hint and frame-to-frame change for steadiness — never uploaded. After a
/// shot it waits for the scene to change before it fires again, so one
/// garment isn't read twice.
///
/// Pops with the items it added (`List<SeedScanned>`).
class SeedScanScreen extends ConsumerStatefulWidget {
  static const path = 'scan';
  static const name = 'onboarding_wardrobe_scan';

  const SeedScanScreen({super.key});

  @override
  ConsumerState<SeedScanScreen> createState() => _SeedScanScreenState();
}

class _SeedScanScreenState extends ConsumerState<SeedScanScreen>
    with WidgetsBindingObserver {
  // Steadiness: mean per-cell luminance change between samples (0–255) that
  // counts as "still", how long it must stay still, and the change that
  // re-arms the auto-shot after a capture.
  static const _stillBelow = 7.0;
  static const _stillFor = Duration(milliseconds: 1500);
  static const _rearmAbove = 18.0;
  static const _darkBelow = 45.0;
  static const _sampleEvery = Duration(milliseconds: 200);
  static const _grid = 12;

  CameraController? _cam;
  _Phase _phase = _Phase.starting;
  bool _torch = false;
  bool _lowLight = false;
  String? _hint;
  Timer? _hintTimer;

  List<double>? _prevGrid;
  DateTime _lastSample = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _stillSince;
  bool _armed = true;
  bool _capturing = false;

  /// The on-device clothing check is running on a still frame.
  bool _checking = false;

  PickedImage? _shot;
  ScanItemResult? _result;
  bool _adding = false;
  final List<SeedScanned> _added = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(analyticsProvider).capture(AnalyticsEvents.scannerOpened, {
      'source': 'onboarding',
    });
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hintTimer?.cancel();
    _cam?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final cam = _cam;
    if (state == AppLifecycleState.inactive) {
      // Not while initialising: the permission prompt itself makes the app
      // inactive.
      if (cam == null || !cam.value.isInitialized) return;
      _cam = null;
      cam.dispose();
    } else if (state == AppLifecycleState.resumed) {
      if (cam != null || _phase == _Phase.starting) return;
      // Mid-read the camera restarts when the user moves on (_backToAiming).
      if (_phase == _Phase.found || _phase == _Phase.reading) return;
      // Also picks up a permission granted in Settings.
      _start();
    }
  }

  // ─── Camera ──────────────────────────────────────────────────────

  Future<void> _start() async {
    setState(() => _phase = _Phase.starting);
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        if (mounted) setState(() => _phase = _Phase.unavailable);
        return;
      }
      final back = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final cam = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.yuv420,
      );
      await cam.initialize();
      if (!mounted) {
        await cam.dispose();
        return;
      }
      _cam = cam;
      await cam.setFlashMode(_torch ? FlashMode.torch : FlashMode.off);
      setState(() => _phase = _Phase.aiming);
      await _startStream();
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(
        () => _phase = e.code.startsWith('CameraAccess')
            ? _Phase.access
            : _Phase.unavailable,
      );
    }
  }

  Future<void> _startStream() async {
    final cam = _cam;
    if (cam == null || cam.value.isStreamingImages) return;
    _prevGrid = null;
    _stillSince = null;
    try {
      await cam.startImageStream(_onFrame);
    } on CameraException {
      // No stream (rare): the shutter still works, there's just no auto-shot.
    }
  }

  Future<void> _stopStream() async {
    final cam = _cam;
    if (cam == null || !cam.value.isStreamingImages) return;
    try {
      await cam.stopImageStream();
    } on CameraException {
      // Already stopped.
    }
  }

  /// Samples a [_grid]² luminance grid from the frame: Y plane on Android
  /// (yuv420), BGRA on iOS.
  List<double>? _sample(CameraImage img) {
    if (img.planes.isEmpty) return null;
    final plane = img.planes.first;
    final bytes = plane.bytes;
    final bgra = img.format.group == ImageFormatGroup.bgra8888;
    final out = <double>[];
    for (var gy = 0; gy < _grid; gy++) {
      final y = ((gy + 0.5) * img.height / _grid).floor();
      for (var gx = 0; gx < _grid; gx++) {
        final x = ((gx + 0.5) * img.width / _grid).floor();
        if (bgra) {
          final i = y * plane.bytesPerRow + x * 4;
          if (i + 2 >= bytes.length) return null;
          out.add(
            0.114 * bytes[i] + 0.587 * bytes[i + 1] + 0.299 * bytes[i + 2],
          );
        } else {
          final i = y * plane.bytesPerRow + x;
          if (i >= bytes.length) return null;
          out.add(bytes[i].toDouble());
        }
      }
    }
    return out;
  }

  void _onFrame(CameraImage img) {
    final now = DateTime.now();
    if (now.difference(_lastSample) < _sampleEvery) return;
    _lastSample = now;
    if (_phase != _Phase.aiming || _capturing || _checking || !mounted) {
      return;
    }
    final grid = _sample(img);
    if (grid == null) return;
    final mean = grid.reduce((a, b) => a + b) / grid.length;
    final prev = _prevGrid;
    var change = 255.0;
    if (prev != null && prev.length == grid.length) {
      var sum = 0.0;
      for (var i = 0; i < grid.length; i++) {
        sum += (grid[i] - prev[i]).abs();
      }
      change = sum / grid.length;
    }
    _prevGrid = grid;

    final dark = mean < _darkBelow;
    if (dark != _lowLight) setState(() => _lowLight = dark);

    if (!_armed) {
      if (change > _rearmAbove) _armed = true;
      _stillSince = null;
      return;
    }
    if (dark || change > _stillBelow) {
      _stillSince = null;
      return;
    }
    _stillSince ??= now;
    if (now.difference(_stillSince!) >= _stillFor) _checkThenCapture(img);
  }

  /// The auto-shot's gate: ask the on-device classifier whether the still
  /// frame shows clothing before taking (and uploading) a photo. Not
  /// clothing → say so and wait for the scene to change; no AI call. If the
  /// check can't run, the shot goes ahead — it's a saving, not a guard.
  Future<void> _checkThenCapture(CameraImage img) async {
    if (_checking) return;
    _checking = true;
    _stillSince = null;
    // Copy the pixels now: the camera reuses this buffer after we return.
    final rgba = frameToRgba(
      FramePlanes.of(img),
      rotation: _cam?.description.sensorOrientation ?? 0,
    );
    var clothing = true;
    if (rgba != null) {
      try {
        final labels = await ref
            .read(garmentClassifierProvider)
            .classify(rgba, 224, 224);
        clothing = labels.looksLikeClothing;
        if (kDebugMode) {
          debugPrint(
            'garment check: ${clothing ? 'clothing' : 'no garment'} '
            '(score ${labels.garmentScore.toStringAsFixed(3)}, '
            'threshold $garmentThreshold) top=${labels.labels.take(3)}',
          );
        }
      } on Exception catch (e) {
        // Can't tell — let the backend decide. A MissingPluginException here
        // means the app was hot-restarted, not rebuilt, since the native
        // classifier was added.
        if (kDebugMode) {
          debugPrint('garment check unavailable, shot let through: $e');
        }
        clothing = true;
      }
    } else if (kDebugMode) {
      debugPrint('garment check skipped: unreadable frame format');
    }
    _checking = false;
    if (!mounted || _phase != _Phase.aiming) return;
    if (clothing) {
      await _capture();
    } else {
      _armed = false; // wait for the camera to move to something else
      _showHint('No garment detected. Point at one piece of clothing.');
    }
  }

  Future<void> _toggleTorch() async {
    final cam = _cam;
    if (cam == null) return;
    final next = !_torch;
    try {
      await cam.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torch = next);
    } on CameraException {
      _showHint('No flash on this camera.');
    }
  }

  void _showHint(String hint) {
    _hintTimer?.cancel();
    setState(() => _hint = hint);
    _hintTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _hint = null);
    });
  }

  // ─── Capture + read ──────────────────────────────────────────────

  Future<void> _capture() async {
    final cam = _cam;
    if (cam == null || _capturing || _phase != _Phase.aiming) return;
    _capturing = true;
    _armed = false;
    setState(() => _phase = _Phase.reading);
    try {
      await _stopStream();
      final file = await cam.takePicture();
      await cam.pausePreview();
      final bytes = await compressUpload(await file.readAsBytes());
      await _read(
        PickedImage(bytes: bytes, filename: 'scan.jpg', mimeType: 'image/jpeg'),
      );
    } on CameraException {
      if (!mounted) return;
      _showHint("Couldn't take the photo. Try again.");
      await _backToAiming();
    } finally {
      _capturing = false;
    }
  }

  /// No usable camera: read a photo from the library instead.
  Future<void> _pickInstead() async {
    final picked = await pickWardrobeImage(context);
    if (picked == null || !mounted) return;
    setState(() => _phase = _Phase.reading);
    await _read(picked);
  }

  Future<void> _read(PickedImage shot) async {
    final analytics = ref.read(analyticsProvider);
    try {
      final result = await ref.read(wardrobeServiceProvider).scanItem(shot);
      analytics.capture(AnalyticsEvents.scannerDetectionSuccess, {
        'category': result.detection.category,
        'source': 'onboarding',
      });
      if (!mounted) return;
      setState(() {
        _shot = shot;
        _result = result;
        _phase = _Phase.found;
      });
    } on ApiException catch (e) {
      analytics.capture(AnalyticsEvents.scannerDetectionFailed, {
        'code': e.code,
        'source': 'onboarding',
      });
      if (!mounted) return;
      _showHint(seedScanErrorMessage(e));
      await _backToAiming();
    }
  }

  Future<void> _backToAiming() async {
    final cam = _cam;
    setState(() {
      _shot = null;
      _result = null;
      if (cam != null) _phase = _Phase.aiming;
    });
    // Disposed while the app was in the background (or never started).
    if (cam == null) return _start();
    try {
      await cam.resumePreview();
    } on CameraException {
      // Preview wasn't paused.
    }
    await _startStream();
  }

  // ─── Add ─────────────────────────────────────────────────────────

  Future<void> _add({String? name, String? category, String? color}) async {
    final result = _result;
    final shot = _shot;
    if (result == null || shot == null || _adding) return;
    final d = result.detection;
    final cat = category ?? d.category;
    setState(() => _adding = true);
    try {
      final item = await seedCreateItem(
        ref,
        name: name ?? d.suggestedName,
        category: cat,
        color: color ?? d.color,
        subcategory: cat == d.category ? d.subcategory : null,
        detection: d,
        image: shot,
        addedVia: 'scan',
      );
      ref.read(analyticsProvider).capture(AnalyticsEvents.scannerItemAdded, {
        'category': cat,
        'source': 'onboarding',
      });
      _added.add(SeedScanned(item: item, image: shot, detection: d));
      SeedFlow.refreshCounts(ref);
      if (!mounted) return;
      showDrapeToast(context, 'Added ${item.name}');
      setState(() => _adding = false);
      await _backToAiming();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _adding = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.statusCode == 429
                ? 'Your free plan holds 30 items. Remove one to add another.'
                : e.message,
          ),
        ),
      );
    }
  }

  Future<void> _change() async {
    final result = _result;
    if (result == null) return;
    final d = result.detection;
    final picked = await showSeedVerifySheet(
      context,
      imageBytes: _shot?.bytes,
      name: d.suggestedName,
      category: d.category,
      color: d.color,
      confidence: d.confidence,
    );
    if (!mounted || picked == null) return;
    switch (picked) {
      case SeedVerifyRemoved():
        await _backToAiming();
      case SeedVerifyConfirmed(:final name, :final category, :final color):
        await _add(name: name, category: category, color: color);
    }
  }

  void _close() => context.pop(_added);

  // ─── Build ───────────────────────────────────────────────────────

  /// The seed so far: the saved pieces plus this session's scans.
  SeedProgress _progress() {
    final items = <String, String>{
      for (final i
          in ref.watch(seedWardrobeProvider).valueOrNull ??
              const <WardrobeItem>[])
        i.id: i.category,
    };
    for (final s in _added) {
      items[s.item.id] = s.item.category;
    }
    return SeedProgress.of(
      items.values,
      dresses: ref.watch(seedCountsDressesProvider),
    );
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress();
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: context.colors.espressoDeep,
        body: switch (_phase) {
          _Phase.access => _AccessView(
            onPickInstead: _pickInstead,
            onClose: _close,
          ),
          _Phase.unavailable => _AccessView(
            unavailable: true,
            onPickInstead: _pickInstead,
            onClose: _close,
          ),
          _ => _viewfinder(progress),
        },
      ),
    );
  }

  Widget _viewfinder(SeedProgress progress) {
    final cam = _cam;
    final size = MediaQuery.sizeOf(context);
    final ready = cam != null && cam.value.isInitialized;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (ready)
          ClipRect(
            child: Transform.scale(
              scale: () {
                final s = size.aspectRatio * cam.value.aspectRatio;
                return s < 1 ? 1 / s : s;
              }(),
              child: Center(child: CameraPreview(cam)),
            ),
          )
        else if (_shot != null)
          Image.memory(_shot!.bytes, fit: BoxFit.cover)
        else
          Center(
            child: CircularProgressIndicator(color: context.colors.brandText),
          ),
        // Warm the bottom so the buttons read over any garment.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, 0.2, 0.65, 1],
              colors: [
                Color(0x6618100A),
                Color(0x0018100A),
                Color(0x0018100A),
                Color(0xCC2A1810),
              ],
            ),
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Row(
                  children: [
                    _CircleButton(
                      icon: Icons.close,
                      tooltip: 'Close',
                      onTap: _close,
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: context.colors.espressoDeep.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: context.colors.tan,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            progress.complete
                                ? '${progress.total} added'
                                : '${progress.toward} of ${progress.goal}',
                            style: SeedText.option(
                              context,
                            ).copyWith(color: context.colors.onAccent),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    _CircleButton(
                      icon: _torch ? Icons.flash_on : Icons.flash_off,
                      tooltip: _torch ? 'Light off' : 'Light on',
                      onTap: ready ? _toggleTorch : null,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(56, 32, 56, 24),
                  child: Stack(
                    children: [
                      const Positioned.fill(
                        child: CustomPaint(painter: _CornersPainter()),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 20,
                        child: _statusPill(),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: _phase == _Phase.found
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SeedPrimaryButton(
                            label: 'Add this item',
                            icon: Icons.arrow_forward,
                            busy: _adding,
                            onPressed: () => _add(),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 52,
                            width: double.infinity,
                            child: TextButton.icon(
                              style: TextButton.styleFrom(
                                backgroundColor: const Color(0xFF1C1C19),
                                foregroundColor: context.colors.onAccent,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: _adding ? null : _change,
                              iconAlignment: IconAlignment.end,
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: context.colors.tan,
                              ),
                              label: Text(
                                'Not right? Change',
                                style: SeedText.option(
                                  context,
                                ).copyWith(color: context.colors.onAccent),
                              ),
                            ),
                          ),
                        ],
                      )
                    : _Shutter(
                        onTap: _phase == _Phase.aiming ? _capture : null,
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statusPill() {
    final result = _result;
    if (_phase == _Phase.found && result != null) {
      final d = result.detection;
      final kind = (d.subcategory ?? '').trim();
      final what = kind.isEmpty
          ? d.suggestedName
          : '${kind[0].toUpperCase()}${kind.substring(1)}';
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Pill(
            background: context.colors.ivory,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check_circle, color: context.colors.sage, size: 22),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    '$what · ${seedCategoryLabel(d.category)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SeedText.option(context).copyWith(fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            result.suggestManualEntry
                ? 'Please double-check'
                : 'Instant AI match',
            style: SeedText.detail(context).copyWith(color: context.colors.onAccent),
          ),
        ],
      );
    }
    final (IconData icon, String label, bool spin) = switch (_phase) {
      _Phase.reading => (Icons.auto_awesome, 'Analyzing cut & fabric...', true),
      _Phase.starting => (
        Icons.photo_camera_outlined,
        'Starting camera…',
        true,
      ),
      _ when _hint != null => (Icons.lightbulb_outline, _hint!, false),
      _ when _lowLight => (
        Icons.lightbulb_outline,
        "Couldn't see that. Try more light.",
        false,
      ),
      _ => (Icons.filter_center_focus, 'Point at one garment', false),
    };
    return Center(
      child: _Pill(
        background: context.colors.espressoDeep.withValues(alpha: 0.7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (spin)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: context.colors.tan,
                ),
              )
            else
              Icon(icon, color: context.colors.tan, size: 20),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: SeedText.option(
                  context,
                ).copyWith(color: context.colors.onAccent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.background, required this.child});

  final Color background;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
    ),
    child: child,
  );
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({required this.icon, required this.tooltip, this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.espressoDeep.withValues(alpha: 0.6),
    shape: const CircleBorder(),
    child: IconButton(
      tooltip: tooltip,
      iconSize: 26,
      padding: const EdgeInsets.all(14),
      icon: Icon(icon, color: context.colors.onAccent),
      onPressed: onTap,
    ),
  );
}

/// Manual shutter, for when the auto-shot doesn't fire.
class _Shutter extends StatelessWidget {
  const _Shutter({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Take photo',
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: context.colors.white, width: 4),
        ),
        padding: const EdgeInsets.all(5),
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: context.colors.white.withValues(
              alpha: onTap == null ? 0.4 : 0.95,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The four rounded viewfinder corners.
class _CornersPainter extends CustomPainter {
  const _CornersPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const len = 34.0;
    const r = 12.0;
    final p = Paint()
      ..color = Colors.white // over the camera, both themes
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    final w = size.width;
    final h = size.height;
    void corner(Offset a, Offset c, Offset b) {
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(c.dx + (a.dx - c.dx).sign * r, c.dy + (a.dy - c.dy).sign * r)
        ..quadraticBezierTo(
          c.dx,
          c.dy,
          c.dx + (b.dx - c.dx).sign * r,
          c.dy + (b.dy - c.dy).sign * r,
        )
        ..lineTo(b.dx, b.dy);
      canvas.drawPath(path, p);
    }

    corner(const Offset(0, len), Offset.zero, const Offset(len, 0));
    corner(Offset(w - len, 0), Offset(w, 0), Offset(w, len));
    corner(Offset(w, h - len), Offset(w, h), Offset(w - len, h));
    corner(Offset(len, h), Offset(0, h), Offset(0, h - len));
  }

  @override
  bool shouldRepaint(_CornersPainter oldDelegate) => false;
}

/// Camera off (permission) or missing (simulator): say so, offer Settings
/// and the photo library instead.
class _AccessView extends StatelessWidget {
  const _AccessView({
    required this.onPickInstead,
    required this.onClose,
    this.unavailable = false,
  });

  final VoidCallback onPickInstead;
  final VoidCallback onClose;
  final bool unavailable;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CircleButton(icon: Icons.close, tooltip: 'Close', onTap: onClose),
            const Spacer(),
            Center(
              child: Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  color: context.colors.white.withValues(alpha: 0.08),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.photo_camera_back_outlined,
                  color: context.colors.tan,
                  size: 40,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Center(
              child: Text(
                unavailable ? 'Camera Unavailable' : 'Camera Access Required',
                textAlign: TextAlign.center,
                style: SeedText.title(
                  context,
                ).copyWith(color: context.colors.brandText),
              ),
            ),
            const SizedBox(height: 10),
            Center(
              child: Text(
                unavailable
                    ? "We couldn't start the camera on this device. You can "
                          'add a photo from your library instead.'
                    : 'To add clothes with your camera, allow camera access in '
                          'Settings. Frames stay on your phone until you add an item.',
                textAlign: TextAlign.center,
                style: SeedText.subtitle(
                  context,
                ).copyWith(color: context.colors.taupeSoft),
              ),
            ),
            const Spacer(),
            if (!unavailable) ...[
              const SeedPrimaryButton(
                label: 'Enable in Settings',
                onPressed: Geolocator.openAppSettings,
              ),
              const SizedBox(height: 8),
            ],
            Center(
              child: TextButton(
                onPressed: onPickInstead,
                child: Text(
                  'Choose a photo instead',
                  style: SeedText.option(
                    context,
                  ).copyWith(color: context.colors.brandText),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 14,
                  color: context.colors.taupe,
                ),
                const SizedBox(width: 6),
                Text(
                  'Photos are stored securely in Canada',
                  style: SeedText.detail(
                    context,
                  ).copyWith(color: context.colors.taupe),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
