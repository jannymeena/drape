import 'package:flutter/material.dart';

import '../../../shared/theme/app_palette.dart';
import 'blueprint_choice_card.dart';
import 'blueprint_scaffold.dart';

/// The Style Blueprint's chip: a pill choice, from the step 6 mockup.
/// Picked, it fills espresso with a white semibold label (no tick);
/// otherwise it's white with a fine warm border (so it shows on white cards
/// too). One look for every step's chips.
class BlueprintChip extends StatelessWidget {
  const BlueprintChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
    this.expand = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Before the label, e.g. a colour dot.
  final Widget? leading;

  /// Fill the width it's given (a grid column), label centred and free to
  /// wrap, rather than hugging the label. Also the larger size: 16 pt label
  /// (step 1's age pills).
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (leading case final l?) ...[l, const SizedBox(width: 8)],
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: expand ? null : 1,
            overflow: expand ? null : TextOverflow.ellipsis,
            style: BlueprintText.optionSupport(context).copyWith(
              fontSize: expand ? 16 : 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? context.colors.onAccent : context.colors.ink,
            ),
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? context.colors.espresso : context.colors.white,
        elevation: selected ? 2 : 0,
        shadowColor: context.colors.black.withValues(alpha: 0.3),
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? context.colors.espresso : BlueprintChoiceCard.line(context),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          // No fixed height: font + padding size the pill, so it grows with
          // the system text size instead of clipping the label.
          child: Padding(
            padding: expand
                ? const EdgeInsets.symmetric(horizontal: 12, vertical: 12)
                : const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: content,
          ),
        ),
      ),
    );
  }
}
