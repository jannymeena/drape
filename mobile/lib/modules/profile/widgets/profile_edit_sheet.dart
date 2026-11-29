import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../../today/today_controller.dart';
import '../profile_hub_service.dart';
import '../profile_labels.dart';
import 'hub_widgets.dart';

/// Saves one edit sheet's answers (`PATCH /profile/style-profile`),
/// refreshes the hub, and — when the change restyled today's looks — reloads
/// Today and says so ("Saved. Refreshing your outfit ideas…"). Throws the
/// [ApiException] so the sheet can keep the change and offer "Try again".
Future<void> saveStyleChanges(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> changes,
) async {
  final saved = await ref.read(profileHubServiceProvider).saveStyle(changes);
  ref.invalidate(profileHubProvider);
  if (saved.restyled) {
    ref.read(todayControllerProvider.notifier).loadFrame();
  }
  if (context.mounted) {
    showDrapeToast(
      context,
      saved.restyled ? 'Saved. Refreshing your outfit ideas…' : 'Saved',
    );
  }
}

/// The edit sheets' frame (`profile_edit_*_sheet`): an [AppBottomSheet] with
/// the field's title, a one-line why, the options, "Last changed …", and a
/// pinned Save (with its saving state) + Cancel. [onSave] throws to keep the
/// sheet open with "Couldn't save. Your change is kept." and Try again.
class ProfileEditSheet extends StatefulWidget {
  const ProfileEditSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    required this.onSave,
    this.lastChanged,
    this.canSave = true,
    this.saveLabel = 'Save',
  });

  final String title;
  final String subtitle;
  final Widget child;
  final Future<void> Function() onSave;
  final DateTime? lastChanged;
  final bool canSave;
  final String saveLabel;

  @override
  State<ProfileEditSheet> createState() => _ProfileEditSheetState();
}

class _ProfileEditSheetState extends State<ProfileEditSheet> {
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave();
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.code == 'network' || e.code == 'timeout'
              ? "Couldn't save. Your change is kept."
              : e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final changed = ProfileLabels.lastChanged(widget.lastChanged);
    return AppBottomSheet(
      title: widget.title,
      heightFactor: 0.9,
      actions: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _saving || !widget.canSave ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.espresso,
                disabledBackgroundColor: _saving
                    ? AppColors.espresso
                    : AppColors.taupeSoft,
                foregroundColor: AppColors.white,
                disabledForegroundColor: AppColors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _saving
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.white,
                          ),
                        ),
                        SizedBox(width: 10),
                        Text('Saving…'),
                      ],
                    )
                  : Text(widget.saveLabel),
            ),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: Text(
              'Cancel',
              style: HubText.title(
                context,
              ).copyWith(fontSize: 14, color: AppColors.inkSoft),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.subtitle,
            textAlign: TextAlign.center,
            style: HubText.subtitle(context).copyWith(fontSize: 13),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            _ErrorBanner(message: _error!, onRetry: _save),
          ],
          const SizedBox(height: 16),
          widget.child,
          if (changed != null) ...[
            const SizedBox(height: 14),
            Text(
              changed,
              textAlign: TextAlign.center,
              style: HubText.subtitle(context),
            ),
          ],
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: AppColors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline,
            size: 18,
            color: AppColors.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: HubText.subtitle(
                context,
              ).copyWith(color: AppColors.onErrorContainer),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            child: Text(
              'Try again',
              style: HubText.title(
                context,
              ).copyWith(color: AppColors.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// An option card: label (+ "Current" tag on the saved answer), optional
/// detail line, radio/check at the end; espresso border + warm tint when
/// picked.
class OptionCard extends StatelessWidget {
  const OptionCard({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.detail,
    this.current = false,
    this.multi = false,
    this.leading,
  });

  final String label;
  final String? detail;
  final bool selected;
  final bool current;
  final bool multi;
  final Widget? leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? const Color(0xFFFFF4EE) : AppColors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? AppColors.espresso : AppColors.taupeSoft,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            label,
                            style: HubText.title(
                              context,
                            ).copyWith(fontSize: 15),
                          ),
                          if (current) const _CurrentTag(),
                        ],
                      ),
                      if (detail != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          detail!,
                          style: HubText.subtitle(
                            context,
                          ).copyWith(fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                _Mark(selected: selected, multi: multi),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CurrentTag extends StatelessWidget {
  const _CurrentTag();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: AppColors.sand,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      'Current',
      style: HubText.subtitle(
        context,
      ).copyWith(fontSize: 10, fontWeight: FontWeight.w600),
    ),
  );
}

class _Mark extends StatelessWidget {
  const _Mark({required this.selected, required this.multi});

  final bool selected;
  final bool multi;

  @override
  Widget build(BuildContext context) {
    final shape = multi ? BoxShape.rectangle : BoxShape.circle;
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: multi ? BorderRadius.circular(6) : null,
        color: selected ? AppColors.espresso : Colors.transparent,
        border: Border.all(
          color: selected ? AppColors.espresso : AppColors.taupe,
          width: 1.5,
        ),
      ),
      alignment: Alignment.center,
      child: selected
          ? (multi
                ? const Icon(Icons.check, size: 15, color: AppColors.white)
                : Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: AppColors.white,
                      shape: BoxShape.circle,
                    ),
                  ))
          : null,
    );
  }
}

/// A small uppercase heading inside a sheet ("DRESS CODE LEVEL").
class SheetHeading extends StatelessWidget {
  const SheetHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 10),
    child: Text(text.toUpperCase(), style: HubText.sectionLabel(context)),
  );
}
