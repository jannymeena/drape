import 'package:flutter/material.dart';

import '../theme/app_palette.dart';

/// The app's on/off switch (the Profile tab's look): a 48×24 pill, dark
/// espresso when on and sand when off, with an ivory knob that slides
/// across. Use it for every on/off setting so they all match. A null
/// [onChanged] makes it read-only.
class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      button: true,
      enabled: onChanged != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 48,
          height: 24,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            // On: deep espresso in light; the mid espresso in dark (its
            // espressoDark is a light heading tone there).
            color: value
                ? (context.colors.isDark
                      ? context.colors.espresso
                      : context.colors.espressoDark)
                : context.colors.sand,
            borderRadius: BorderRadius.circular(999),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 160),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                // The knob: ivory in light, white on the dark track.
                color: context.colors.isDark
                    ? context.colors.onAccent
                    : context.colors.ivory,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 2)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
