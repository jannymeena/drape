import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/theme/app_palette.dart';
import '../widgets/blueprint_scaffold.dart';
import 'shape_analyzing_screen.dart';
import 'shape_finder_controller.dart';
import 'shape_finder_ui.dart';
import 'shape_photo_error_screen.dart';
import 'shape_photo_frame.dart';
import '../../../shared/widgets/app_switch.dart';

/// The photo framing check: the shot with shoulder / waist / hip guides, and
/// the option to blur the face before it's analyzed. "Use This Photo" draws
/// both into a new image, which the rest of the flow uses instead.
class ShapePhotoReviewScreen extends ConsumerStatefulWidget {
  static const path = '/onboarding/blueprint/shape/photo/review';
  static const name = 'shape_photo_review';

  const ShapePhotoReviewScreen({super.key});

  @override
  ConsumerState<ShapePhotoReviewScreen> createState() =>
      _ShapePhotoReviewScreenState();
}

class _ShapePhotoReviewScreenState
    extends ConsumerState<ShapePhotoReviewScreen> {
  bool _framing = false;

  Future<void> _usePhoto() async {
    if (_framing) return;
    setState(() => _framing = true);
    String next;
    try {
      await ref.read(shapeFinderProvider.notifier).framePhoto();
      next = ShapeAnalyzingScreen.name;
    } on PhotoUnreadableException {
      next = ShapePhotoErrorScreen.name;
    }
    if (!mounted) return;
    context.pushReplacementNamed(next);
  }

  @override
  Widget build(BuildContext context) {
    final finder = ref.watch(shapeFinderProvider);
    final edit = ref.read(shapeFinderProvider.notifier);
    final photo = finder.photo;
    return ShapeFinderScaffold(
      section: 'Framing check',
      onForward: photo == null || _framing ? null : _usePhoto,
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ShapeFinderSecondaryButton(
            label: 'Retake Photo',
            leading: Icons.photo_camera_outlined,
            onPressed: _framing ? null : () => Navigator.of(context).pop(),
          ),
          const SizedBox(height: 10),
          ShapeFinderPrimaryButton(
            label: _framing ? 'Preparing photo…' : 'Use This Photo',
            trailing: _framing ? null : Icons.arrow_forward,
            onPressed: photo == null || _framing ? null : _usePhoto,
          ),
        ],
      ),
      children: [
        const ShapeFinderHeading(
          'Check your photo',
          body: 'Make sure your whole body is visible from head to toe.',
        ),
        const SizedBox(height: 16),
        if (photo != null)
          ShapePhotoFrame(
            file: File(photo.path),
            photoSize: finder.photoSize,
            guides: finder.guides,
            faceBlur: finder.blurFace ? finder.faceBlur : null,
            onNudgeGuide: edit.nudgeGuide,
            onMoveFaceBlur: edit.moveFaceBlur,
            onGrowFaceBlur: edit.growFaceBlur,
            onScaleFaceBlur: edit.scaleFaceBlur,
            badges: [
              Positioned(
                left: 12,
                top: 12,
                child: finder.detecting
                    ? ShapePhotoChip(
                        leading: SizedBox.square(
                          dimension: 10,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: context.colors.espressoDark,
                          ),
                        ),
                        label: 'FINDING YOU…',
                      )
                    : const ShapePhotoChip(
                        leading: _Dot(),
                        label: 'FRAMING GUIDE',
                      ),
              ),
              if (finder.blurFace)
                Positioned(
                  right: 12,
                  top: 12,
                  child: ShapePhotoChip(
                    leading: Icon(
                      Icons.lock,
                      size: 12,
                      color: context.colors.espressoDark,
                    ),
                    label: 'Face blurred',
                  ),
                ),
            ],
          ),
        const SizedBox(height: 12),
        _Hint(
          Icons.unfold_more,
          'Drag the Shoulders, Waist and Hips lines to line up with your body.',
        ),
        if (finder.blurFace)
          _Hint(
            Icons.blur_on,
            'Drag the circle over your face. Pinch it, or pull its handle, '
            'to resize.',
          ),
        const SizedBox(height: 12),
        ShapeFinderCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          radius: 16,
          child: Row(
            children: [
              ShapeFinderBadgeIcon(
                Icons.visibility_off_outlined,
                size: 40,
                background: context.colors.ivoryWarm,
                color: context.colors.espressoDark,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Blur my face',
                      style: BlueprintText.option(
                        context,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      'Hides facial features during analysis',
                      style: BlueprintText.caption(
                        context,
                      ).copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
              AppSwitch(
                value: finder.blurFace,
                onChanged: edit.setBlurFace,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(
        color: context.colors.sage,
        shape: BoxShape.circle,
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: context.colors.espresso),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: BlueprintText.optionSupport(
                context,
              ).copyWith(fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}
