import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../../today/today_controller.dart';
import '../profile_hub_service.dart';
import '../profile_labels.dart';
import 'hub_widgets.dart';

/// Saves one edit sheet's answers (`PATCH /profile/style-profile`),
/// refreshes the hub, and — when the change restyled today's looks — reloads
/// Today. Returns the confirmation to show ("Saved. Refreshing your outfit
/// ideas…"). Takes the [ProviderContainer], not a widget's ref, so it can
/// run after the sheet that asked for it has closed. Throws [ApiException].
Future<String> saveStyleChanges(
  ProviderContainer container,
  Map<String, dynamic> changes,
) async {
  final saved = await container
      .read(profileHubServiceProvider)
      .saveStyle(changes);
  container.invalidate(profileHubProvider);
  if (saved.restyled) {
    container.read(todayControllerProvider.notifier).loadFrame();
  }
  return saved.restyled ? 'Saved. Refreshing your outfit ideas…' : 'Saved';
}

/// One sheet's save: does the work, returns the confirmation to show.
typedef SheetSave = Future<String> Function(ProviderContainer container);

/// The edit sheets' frame (`profile_edit_*_sheet`): an [AppBottomSheet] with
/// the field's title, a one-line why, the options, "Last changed …", and a
/// pinned Save (with its saving state) + Cancel, and an optional [footnote]
/// under them.
///
/// Closing the sheet any other way than Cancel — dragging it down, tapping
/// outside, the back button — saves a [dirty] sheet too; Cancel discards.
/// A failed Save keeps the sheet open with "Couldn't save. Your change is
/// kept." and Try again; a failed save-on-close says so in a snackbar.
class ProfileEditSheet extends StatefulWidget {
  const ProfileEditSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    required this.onSave,
    required this.dirty,
    this.lastChanged,
    this.canSave = true,
    this.saveLabel = 'Save',
    this.footnote,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final SheetSave onSave;

  /// Something changed since the sheet opened.
  final bool dirty;
  final DateTime? lastChanged;
  final bool canSave;
  final String saveLabel;
  final Widget? footnote;

  @override
  State<ProfileEditSheet> createState() => _ProfileEditSheetState();
}

class _ProfileEditSheetState extends State<ProfileEditSheet> {
  bool _saving = false;
  bool _done = false;
  String? _error;
  late ProviderContainer _container;
  ScaffoldMessengerState? _messenger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _container = ProviderScope.containerOf(context, listen: false);
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final message = await widget.onSave(_container);
      _done = true;
      if (mounted) Navigator.of(context).pop(true);
      if (_messenger case final m?) showDrapeToastOn(m, message);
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

  /// Dismissed without Save or Cancel: save what changed, in the background.
  void _saveOnClose() {
    if (_done || _saving || !widget.dirty || !widget.canSave) return;
    final messenger = _messenger;
    widget
        .onSave(_container)
        .then(
          (message) {
            if (messenger != null) showDrapeToastOn(messenger, message);
          },
          onError: (Object e) {
            messenger?.showSnackBar(
              SnackBar(
                content: Text(
                  e is ApiException ? e.message : "Couldn't save your change.",
                ),
              ),
            );
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final changed = ProfileLabels.lastChanged(widget.lastChanged);
    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop && result == null) _saveOnClose();
      },
      child: AppBottomSheet(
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
                  backgroundColor: context.colors.espresso,
                  disabledBackgroundColor: _saving
                      ? context.colors.espresso
                      : context.colors.taupeSoft,
                  foregroundColor: context.colors.onAccent,
                  disabledForegroundColor: context.colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _saving
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: context.colors.onAccent,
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
              onPressed: _saving
                  ? null
                  : () {
                      _done = true;
                      Navigator.of(context).pop(false);
                    },
              child: Text(
                'Cancel',
                style: HubText.title(
                  context,
                ).copyWith(fontSize: 14, color: context.colors.inkSoft),
              ),
            ),
            ?widget.footnote,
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
        color: context.colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline,
            size: 18,
            color: context.colors.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: HubText.subtitle(
                context,
              ).copyWith(color: context.colors.onErrorContainer),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            child: Text(
              'Try again',
              style: HubText.title(
                context,
              ).copyWith(color: context.colors.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// An option card: label (+ "Current" tag on the saved answer while another
/// one is picked), optional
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
        color: selected
          ? (context.colors.isDark ? context.colors.ivoryHigh : const Color(0xFFFFF4EE))
          : context.colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? context.colors.espresso : context.colors.taupeSoft,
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
                          if (current && !selected) const _CurrentTag(),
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
      color: context.colors.sand,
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
        color: selected ? context.colors.espresso : Colors.transparent,
        border: Border.all(
          color: selected ? context.colors.espresso : context.colors.taupe,
          width: 1.5,
        ),
      ),
      alignment: Alignment.center,
      child: selected
          ? (multi
                ? Icon(Icons.check, size: 15, color: context.colors.onAccent)
                : Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: context.colors.white,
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
