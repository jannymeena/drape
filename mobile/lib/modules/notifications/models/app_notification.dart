import 'package:flutter/material.dart';

/// What a notification is about — drives its icon and action button. The
/// wire names are the backend's `kind`s (`GET /notifications`).
enum NotificationKind {
  /// A friend who used the user's link activated ("Maya T. joined…").
  referral('referral', Icons.card_giftcard_outlined, 'Invite more'),

  /// Logging-streak milestone ("7-day streak!").
  streak('streak', Icons.local_fire_department_outlined, 'Share'),

  /// This week's free allowance ran out.
  limitReached('limit_reached', Icons.workspace_premium_outlined, 'See Pro');

  const NotificationKind(this.wire, this.icon, this.actionLabel);
  final String wire;
  final IconData icon;

  /// The outlined button under the body.
  final String actionLabel;

  /// Null for a kind this build doesn't know (a newer backend) — skipped.
  static NotificationKind? fromWire(String? wire) {
    for (final k in values) {
      if (k.wire == wire) return k;
    }
    return null;
  }
}

/// One entry in the Notifications feed.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.at,
    this.unread = false,
    this.progress,
    this.progressTotal,
    this.progressLabel,
    this.streakDays,
  });

  final String id;
  final NotificationKind kind;
  final String title;
  final String body;
  final DateTime at;
  final bool unread;

  /// Optional progress bar (referral tier): [progress] of [progressTotal],
  /// captioned [progressLabel] ("Tier progress").
  final int? progress;
  final int? progressTotal;
  final String? progressLabel;

  /// The streak a [NotificationKind.streak] entry celebrates (for Share).
  final int? streakDays;

  /// Null for an unknown kind.
  static AppNotification? fromJson(Map<String, dynamic> j) {
    final kind = NotificationKind.fromWire(j['kind'] as String?);
    if (kind == null) return null;
    final data = (j['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    final referral = kind == NotificationKind.referral;
    return AppNotification(
      id: j['id'] as String,
      kind: kind,
      title: j['title'] as String,
      body: j['body'] as String,
      at: DateTime.parse(j['created_at'] as String).toLocal(),
      unread: !(j['read'] as bool? ?? false),
      progress: referral ? data['progress'] as int? : null,
      progressTotal: referral ? data['goal'] as int? : null,
      progressLabel: referral ? 'Tier progress' : null,
      streakDays: data['days'] as int?,
    );
  }

  AppNotification copyWith({bool? unread}) => AppNotification(
    id: id,
    kind: kind,
    title: title,
    body: body,
    at: at,
    unread: unread ?? this.unread,
    progress: progress,
    progressTotal: progressTotal,
    progressLabel: progressLabel,
    streakDays: streakDays,
  );
}

/// What the app needs to schedule its own evening streak reminder.
class StreakContext {
  const StreakContext({this.days = 0, this.loggedToday = false});

  final int days;
  final bool loggedToday;

  factory StreakContext.fromJson(Map<String, dynamic>? j) => StreakContext(
    days: j?['streak_days'] as int? ?? 0,
    loggedToday: j?['logged_today'] as bool? ?? false,
  );
}
