import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/sub_page_app_bar.dart';

/// Header of every screen pushed from the Stylist tab: the shared
/// [SubPageAppBar] titled "Stylist" (or [title]), with an optional action.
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
  Widget build(BuildContext context) => SubPageAppBar(
    primary: false,
    title: title,
    actions: [
      if (actionIcon != null)
        IconButton(
          tooltip: actionTooltip,
          icon: Icon(actionIcon, color: context.colors.espresso),
          onPressed: onAction,
        ),
    ],
  );
}

/// Small rounded pill: "1 free this week", "2 of 25 chats left this week".
class StylistPill extends StatelessWidget {
  const StylistPill(
    this.label, {
    super.key,
    this.icon,
    this.dot,
    this.color,
    this.ink,
  });

  final String label;
  final IconData? icon;

  /// A small status dot before the label (e.g. sage = available).
  final Color? dot;
  final Color? color;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final ink = this.ink ?? context.colors.espressoDark;
    final color = this.color ?? context.colors.ivoryWarm;
    return Container(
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
              color: context.colors.inkSoft,
              letterSpacing: 1.6,
            ),
          ),
        ),
        if (trailing != null)
          Text(
            trailing!,
            style: text.labelSmall?.copyWith(
              color: trailingColor ?? context.colors.taupe,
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
        color: context.colors.white,
        borderRadius: BorderRadius.circular(32),
        // The "Enable wardrobe mode" card's warm gold edge.
        border: Border.all(color: context.colors.goldSoft),
        boxShadow: [
          BoxShadow(
            color: context.colors.espressoDark.withValues(alpha: 0.08),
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
                        decoration: BoxDecoration(
                          color: context.colors.fillStrong,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.close,
                          size: 12,
                          color: context.colors.onAccent,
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
              icon: Icon(
                Icons.photo_camera_outlined,
                color: context.colors.espressoDark,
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
                      color: ready ? context.colors.fillStrong : context.colors.sand,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.arrow_upward,
                      color: ready ? context.colors.onAccent : context.colors.taupe,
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
