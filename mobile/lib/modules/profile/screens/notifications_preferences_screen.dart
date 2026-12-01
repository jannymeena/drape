import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_palette.dart';
import '../models/app_settings.dart';
import '../profile_hub_service.dart';
import '../settings_service.dart';
import '../../../shared/widgets/sub_page_app_bar.dart';
import '../../../shared/widgets/app_switch.dart';

class NotificationsPreferencesScreen extends ConsumerStatefulWidget {
  static const path = 'notifications';
  static const name = 'profile_notifications';

  const NotificationsPreferencesScreen({super.key});

  @override
  ConsumerState<NotificationsPreferencesScreen> createState() =>
      _NotificationsPreferencesScreenState();
}

class _NotificationsPreferencesScreenState
    extends ConsumerState<NotificationsPreferencesScreen> {
  // Only what the app acts on: "Enable Push Notifications" and the outfit
  // reminders (the phone's own: the morning outfit reminder at the chosen
  // time, plus the evening plan-tomorrow and keep-your-streak nudges — see
  // notifications/reminders.dart). The other stored settings (suggestions,
  // insights, quiet hours, emails) have nothing behind them yet, so they
  // aren't offered.
  bool _pushEnabled = true;
  bool _outfitReminders = true;
  String _reminderTime = '07:30';

  bool _seeded = false;

  void _seedOnce(AppSettings s) {
    if (_seeded) return;
    _seeded = true;
    _pushEnabled = s.pushEnabled;
    _outfitReminders = s.outfitReminders;
    _reminderTime = s.outfitReminderTime;
  }

  /// Saves one setting (optimistically applied by the caller) and refreshes
  /// the profile, which re-plans the reminders; reverts on failure.
  Future<void> _save(String key, Object value, VoidCallback revert) async {
    try {
      await ref.read(settingsServiceProvider).updateSettings({key: value});
      ref.invalidate(profileHubProvider);
    } catch (e) {
      if (!mounted) return;
      setState(revert);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException
                ? e.message
                : "Couldn't save — check your connection.",
          ),
        ),
      );
    }
  }

  void _toggle(String key, bool value, void Function(bool) apply) {
    setState(() => apply(value));
    _save(key, value, () => apply(!value));
  }

  TimeOfDay get _time {
    final parts = _reminderTime.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  Future<void> _changeTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked == null || !mounted) return;
    String two(int n) => n.toString().padLeft(2, '0');
    final before = _reminderTime;
    final next = '${two(picked.hour)}:${two(picked.minute)}';
    setState(() => _reminderTime = next);
    await _save('outfit_reminder_time', next, () => _reminderTime = before);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(settingsProvider);
    return Scaffold(
      backgroundColor: context.colors.ivory,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            SubPageAppBar(
              primary: false,
              title: 'Notifications', onBack: () => context.pop()),
            Expanded(
              child: async.when(
                loading: () => Center(
                  child: CircularProgressIndicator(color: context.colors.espresso),
                ),
                error: (e, _) => _ErrorState(
                  message: e is ApiException
                      ? e.message
                      : "We couldn't load your preferences.",
                  onRetry: () => ref.invalidate(settingsProvider),
                ),
                data: (s) {
                  _seedOnce(s);
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    children: [
                  Text(
                    'Reminders come from your phone, so they arrive even '
                    'when you haven’t opened the app.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  _ToggleCard(
                    icon: Icons.notifications_outlined,
                    label: 'Enable Push Notifications',
                    subtitle: 'Turns all reminders on or off',
                    value: _pushEnabled,
                    onChanged: (v) =>
                        _toggle('push_enabled', v, (x) => _pushEnabled = x),
                  ),
                  const SizedBox(height: 24),
                  _SectionLabel('REMINDERS'),
                  const SizedBox(height: 10),
                  _ToggleCard(
                    icon: Icons.alarm_outlined,
                    label: 'Outfit Reminders',
                    subtitle:
                        'Each morning to see your outfit, plus evening nudges '
                        'to plan tomorrow and keep your streak',
                    value: _outfitReminders,
                    onChanged: (v) => _toggle(
                      'outfit_reminders',
                      v,
                      (x) => _outfitReminders = x,
                    ),
                    extra: _outfitReminders
                        ? InkWell(
                            onTap: _changeTime,
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Row(
                                children: [
                                  Text(
                                    'MORNING REMINDER',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: context.colors.taupe,
                                          letterSpacing: 1.2,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    _time.format(context),
                                    style:
                                        Theme.of(context).textTheme.titleSmall,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'CHANGE',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: context.colors.gold,
                                          letterSpacing: 1.2,
                                          fontWeight: FontWeight.w700,
                                          decoration: TextDecoration.underline,
                                          decorationColor: context.colors.gold,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : null,
                  ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String label;
  const _SectionLabel(this.label);

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: context.colors.taupe,
            letterSpacing: 1.4,
            fontWeight: FontWeight.w700,
          ),
    );
  }
}

class _ToggleCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Widget? extra;

  const _ToggleCard({
    required this.icon,
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.extra,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.taupeSoft.withValues(alpha: 0.4)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: context.colors.ivoryWarm,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: context.colors.espresso, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: Theme.of(context).textTheme.titleSmall),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle!,
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ],
                ),
              ),
              AppSwitch(value: value, onChanged: onChanged),
            ],
          ),
          ?extra,
        ],
      ),
    );
  }
}
