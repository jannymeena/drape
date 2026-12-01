import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../models/profile_hub.dart';
import '../profile_hub_service.dart';
import '../widgets/hub_widgets.dart';

/// The profile photo (`handoff/Profile_Settings/profile_photo_*_frame_a/b/c`):
/// A — options sheet (take, choose, remove); B — crop and preview in a
/// circle (pinch, drag, rotate 90°, reset); C — "Photo updated", or "Couldn't
/// save" with a retry. The app crops; the backend stores a 512px square.
class ProfilePhotoFlow {
  ProfilePhotoFlow._();

  static Future<void> start(
    BuildContext context,
    WidgetRef ref,
    ProfileHub hub,
  ) async {
    final choice = await AppBottomSheet.show<String>(
      context,
      builder: (c) => AppBottomSheet(
        title: 'Profile photo',
        child: Column(
          children: [
            HubRow(
              icon: Icons.photo_camera_outlined,
              title: 'Take photo',
              onTap: () => Navigator.of(c).pop('camera'),
            ),
            HubRow(
              icon: Icons.photo_library_outlined,
              title: 'Choose from library',
              onTap: () => Navigator.of(c).pop('library'),
            ),
            if (hub.account.avatarUrl != null)
              HubRow(
                icon: Icons.delete_outline,
                title: 'Remove photo',
                danger: true,
                onTap: () => Navigator.of(c).pop('remove'),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == 'remove') {
      await _remove(context, ref);
      return;
    }
    final file = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 2048,
      maxHeight: 2048,
    );
    if (file == null || !context.mounted) return;
    final bytes = await file.readAsBytes();
    if (!context.mounted) return;
    final cropped = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _CropScreen(bytes: bytes),
      ),
    );
    if (cropped == null || !context.mounted) return;
    await _upload(context, ref, cropped);
  }

  static Future<void> _upload(
    BuildContext context,
    WidgetRef ref,
    Uint8List png,
  ) async {
    try {
      await ref
          .read(profileHubServiceProvider)
          .setPhoto(png, filename: 'photo.png');
      ref.invalidate(profileHubProvider);
      if (context.mounted) showDrapeToast(context, 'Photo updated');
    } on ApiException {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("Couldn't save your photo."),
          action: SnackBarAction(
            label: 'Retry',
            onPressed: () => _upload(context, ref, png),
          ),
        ),
      );
    }
  }

  static Future<void> _remove(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(profileHubServiceProvider).removePhoto();
      ref.invalidate(profileHubProvider);
      if (context.mounted) showDrapeToast(context, 'Photo removed');
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }
}

/// Frame B: the photo under a circular window; pinch to zoom, drag to place,
/// rotate in quarter turns. Save renders what's inside the circle's square.
class _CropScreen extends StatefulWidget {
  const _CropScreen({required this.bytes});

  final Uint8List bytes;

  @override
  State<_CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<_CropScreen> {
  final _boundary = GlobalKey();
  final _transform = TransformationController();
  int _turns = 0;
  bool _saving = false;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _reset() => setState(() {
    _turns = 0;
    _transform.value = Matrix4.identity();
  });

  Future<void> _save() async {
    setState(() => _saving = true);
    final boundary =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final scale = 1024 / boundary.size.width;
    final image = await boundary.toImage(pixelRatio: scale);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (!mounted) return;
    Navigator.of(context).pop(data!.buffer.asUint8List());
  }

  @override
  Widget build(BuildContext context) {
    final side = MediaQuery.sizeOf(context).width - 48;
    return Scaffold(
      backgroundColor: context.colors.espressoDeep,
      appBar: AppBar(
        backgroundColor: context.colors.espressoDeep,
        foregroundColor: context.colors.onAccent,
        title: const Text('Crop'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(
              'Save',
              style: TextStyle(
                color: context.colors.onAccent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const Spacer(),
          Center(
            child: SizedBox(
              width: side,
              height: side,
              child: Stack(
                children: [
                  RepaintBoundary(
                    key: _boundary,
                    child: ClipRect(
                      child: InteractiveViewer(
                        transformationController: _transform,
                        minScale: 1,
                        maxScale: 5,
                        child: SizedBox(
                          width: side,
                          height: side,
                          child: RotatedBox(
                            quarterTurns: _turns,
                            child: Image.memory(
                              widget.bytes,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  IgnorePointer(
                    child: CustomPaint(
                      size: Size(side, side),
                      painter: _CircleMask(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Pinch to zoom and drag to position within the circle',
            style: TextStyle(color: context.colors.brandText),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.only(bottom: 32),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => setState(() => _turns = (_turns + 1) % 4),
                  icon: Icon(
                    Icons.rotate_90_degrees_cw_outlined,
                    color: context.colors.onAccent,
                  ),
                  label: Text(
                    'Rotate 90°',
                    style: TextStyle(color: context.colors.onAccent),
                  ),
                ),
                const SizedBox(width: 24),
                TextButton.icon(
                  onPressed: _reset,
                  icon: Icon(Icons.restart_alt, color: context.colors.onAccent),
                  label: Text(
                    'Reset',
                    style: TextStyle(color: context.colors.onAccent),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Darkens everything outside the crop circle.
class _CircleMask extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final path = Path()
      ..addRect(rect)
      ..addOval(rect.deflate(1))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      path,
      Paint()..color = AppPalette.light.espressoDeep.withValues(alpha: 0.6),
    );
    canvas.drawOval(
      rect.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white, // over the photo, both themes
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
