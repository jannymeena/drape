import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/titled_screen_header.dart';
import '../../profile/screens/profile_hub_screen.dart' show ProfileHubScreen;

/// Header of every screen pushed from the Stylist tab: back, the centred
/// serif title ("Stylist"), an optional action and the profile button.
class StylistHeader extends StatelessWidget {
  const StylistHeader({
    super.key,
    this.title = 'Stylist',
    this.actionIcon,
    this.actionTooltip,
    this.onAction,
  });

  final String title;
  final IconData? actionIcon;
  final String? actionTooltip;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => TitledScreenHeader(
    title: title,
    onBack: () => context.canPop() ? context.pop() : null,
    onProfile: () => context.goNamed(ProfileHubScreen.name),
    actionIcon: actionIcon,
    actionTooltip: actionTooltip,
    onAction: onAction,
  );
}

/// Small rounded pill: "1 free this week", "2 of 25 chats left this week".
class StylistPill extends StatelessWidget {
  const StylistPill(
    this.label, {
    super.key,
    this.icon,
    this.dot,
    this.color = AppColors.ivoryWarm,
    this.ink = AppColors.espressoDark,
  });

  final String label;
  final IconData? icon;

  /// A small status dot before the label (e.g. sage = available).
  final Color? dot;
  final Color color;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dot != null) ...[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
        ],
        if (icon != null) ...[
          Icon(icon, size: 14, color: ink),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

/// "TRY ASKING", "STYLIST ATELIER TOOLS" — small caps section label with an
/// optional right-hand note.
class StylistSectionLabel extends StatelessWidget {
  const StylistSectionLabel(
    this.label, {
    super.key,
    this.trailing,
    this.trailingColor,
  });

  final String label;
  final String? trailing;
  final Color? trailingColor;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label.toUpperCase(),
            style: text.labelMedium?.copyWith(
              color: AppColors.inkSoft,
              letterSpacing: 1.6,
            ),
          ),
        ),
        if (trailing != null)
          Text(
            trailing!,
            style: text.labelSmall?.copyWith(
              color: trailingColor ?? AppColors.taupe,
              fontStyle: trailingColor == null ? FontStyle.italic : null,
              letterSpacing: trailingColor == null ? 0 : 1.2,
            ),
          ),
      ],
    );
  }
}

/// Room to leave under a list so its last item can scroll clear of the
/// floating [StylistComposer].
const composerClearance = 100.0;

/// The ask bar floating at the bottom of the Stylist: camera (attach a photo
/// of a piece), the question, and send. Dictation comes from the keyboard.
class StylistComposer extends StatelessWidget {
  const StylistComposer({
    super.key,
    required this.controller,
    required this.onSend,
    required this.onCamera,
    this.photo,
    this.onRemovePhoto,
    this.enabled = true,
    this.hint = 'Ask your stylist…',
    this.focusNode,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final VoidCallback onCamera;
  final Uint8List? photo;
  final VoidCallback? onRemovePhoto;
  final bool enabled;
  final String hint;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(32),
        boxShadow: [
          BoxShadow(
            color: AppColors.espressoDark.withValues(alpha: 0.08),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          if (photo != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 4),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.memory(
                      photo!,
                      width: 40,
                      height: 40,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Positioned(
                    top: -6,
                    right: -6,
                    child: GestureDetector(
                      onTap: onRemovePhoto,
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: const BoxDecoration(
                          color: AppColors.espressoDark,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.close,
                          size: 12,
                          color: AppColors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            IconButton(
              tooltip: 'Add a photo',
              onPressed: enabled ? onCamera : null,
              icon: const Icon(
                Icons.photo_camera_outlined,
                color: AppColors.espressoDark,
              ),
            ),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              enabled: enabled,
              minLines: 1,
              maxLines: 4,
              maxLength: 500,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: (_) => onSend(),
              decoration: InputDecoration(
                hintText: hint,
                counterText: '',
                border: InputBorder.none,
                isDense: true,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 10,
                ),
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              final ready = enabled && value.text.trim().isNotEmpty;
              return Semantics(
                button: true,
                label: 'Send',
                child: GestureDetector(
                  onTap: ready ? onSend : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: ready ? AppColors.espressoDark : AppColors.sand,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.arrow_upward,
                      color: ready ? AppColors.white : AppColors.taupe,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
