/// The Profile tab's data (`GET /profile/hub`, `GET/PATCH
/// /profile/style-profile`) — backend `app/schemas/profile_hub.py` and
/// `StyleProfileView`.
library;

import 'app_settings.dart';

DateTime? _date(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;
List<String>? _strings(Object? v) => (v as List?)?.cast<String>();

/// The user's sizes ("Sizes" row) — free-text labels, any may be empty.
class Sizes {
  const Sizes({this.tops, this.bottoms, this.dresses, this.shoes});

  final String? tops;
  final String? bottoms;
  final String? dresses;
  final String? shoes;

  bool get isEmpty =>
      [tops, bottoms, dresses, shoes].every((s) => (s ?? '').isEmpty);

  factory Sizes.fromJson(Map<String, dynamic>? json) => Sizes(
    tops: json?['tops'] as String?,
    bottoms: json?['bottoms'] as String?,
    dresses: json?['dresses'] as String?,
    shoes: json?['shoes'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'tops': _blankToNull(tops),
    'bottoms': _blankToNull(bottoms),
    'dresses': _blankToNull(dresses),
    'shoes': _blankToNull(shoes),
  };

  static String? _blankToNull(String? s) =>
      (s ?? '').trim().isEmpty ? null : s!.trim();
}

/// Every About You / Your Style answer, as stored (backend literals).
class StyleProfile {
  const StyleProfile({
    this.shoppingStyle,
    this.ageRange,
    this.styleGoals = const [],
    this.personalize = true,
    this.bodyShape,
    this.fitTops,
    this.fitBottoms,
    this.styleAesthetics = const [],
    this.microAesthetics = const [],
    this.skinShade,
    this.undertone,
    this.colorPalettes = const [],
    this.avoidColors = const [],
    this.occupations = const [],
    this.occupationOther,
    this.dressCode,
    this.dayFormality,
    this.impressionGoal,
    this.shoppingFeelings = const [],
    this.accessories,
    this.brandTier,
    this.threeMonthFeelings = const [],
    this.sizes = const Sizes(),
    this.budgetBand,
    this.budgetFilter = false,
    this.changedAt = const {},
  });

  final String? shoppingStyle;
  final String? ageRange;
  final List<String> styleGoals;
  final bool personalize;
  final String? bodyShape;
  final String? fitTops;
  final String? fitBottoms;
  final List<String> styleAesthetics;
  final List<String> microAesthetics;
  final int? skinShade;
  final String? undertone;
  final List<String> colorPalettes;
  final List<String> avoidColors;
  final List<String> occupations;
  final String? occupationOther;
  final String? dressCode;
  final String? dayFormality;
  final String? impressionGoal;
  final List<String> shoppingFeelings;
  final String? accessories;
  final String? brandTier;
  final List<String> threeMonthFeelings;
  final Sizes sizes;

  /// `under_50` | `50_150` | `150_400` | `400_plus`.
  final String? budgetBand;
  final bool budgetFilter;

  /// When each answer last changed ("Last changed Oct 12"), by API field.
  final Map<String, DateTime> changedAt;

  /// The latest change among [fields] — a sheet saves several at once.
  DateTime? lastChanged(Iterable<String> fields) {
    DateTime? latest;
    for (final f in fields) {
      final d = changedAt[f];
      if (d != null && (latest == null || d.isAfter(latest))) latest = d;
    }
    return latest;
  }

  factory StyleProfile.fromJson(Map<String, dynamic> json) {
    final sp =
        (json['style_profile'] as Map?)?.cast<String, dynamic>() ?? const {};
    final changed = <String, DateTime>{};
    ((json['changed_at'] as Map?) ?? const {}).forEach((k, v) {
      final d = _date(v);
      if (d != null) changed[k as String] = d;
    });
    return StyleProfile(
      shoppingStyle: json['shopping_style'] as String?,
      ageRange: json['age_range'] as String?,
      styleGoals: _strings(json['style_goals']) ?? const [],
      personalize: json['personalize'] as bool? ?? true,
      bodyShape: sp['body_shape'] as String?,
      fitTops: sp['fit_tops'] as String?,
      fitBottoms: sp['fit_bottoms'] as String?,
      styleAesthetics: _strings(sp['style_aesthetics']) ?? const [],
      microAesthetics: _strings(sp['micro_aesthetics']) ?? const [],
      skinShade: sp['skin_shade'] as int?,
      undertone: sp['undertone'] as String?,
      colorPalettes: _strings(sp['color_palettes']) ?? const [],
      avoidColors: _strings(sp['avoid_colors']) ?? const [],
      occupations: _strings(sp['occupations']) ?? const [],
      occupationOther: sp['occupation_other'] as String?,
      dressCode: sp['dress_code'] as String?,
      dayFormality: sp['day_formality'] as String?,
      impressionGoal: sp['impression_goal'] as String?,
      shoppingFeelings: _strings(sp['shopping_feelings']) ?? const [],
      accessories: sp['accessories'] as String?,
      brandTier: sp['brand_tier'] as String?,
      threeMonthFeelings: _strings(sp['three_month_feelings']) ?? const [],
      sizes: Sizes.fromJson((sp['sizes'] as Map?)?.cast<String, dynamic>()),
      budgetBand: sp['budget_band'] as String?,
      budgetFilter: sp['budget_filter'] as bool? ?? false,
      changedAt: changed,
    );
  }
}

/// `PATCH /profile/style-profile`'s answer: the saved profile, and whether
/// today's looks are being made again ("Refreshing your outfit ideas…").
class StyleProfileSaved {
  const StyleProfileSaved(this.profile, {required this.restyled});

  final StyleProfile profile;
  final bool restyled;
}

class HubAccount {
  const HubAccount({
    required this.displayName,
    required this.email,
    required this.authMethod,
    required this.memberSince,
    this.avatarUrl,
  });

  final String displayName;
  final String email;

  /// `email` | `apple` | `google`.
  final String authMethod;
  final String? avatarUrl;
  final DateTime memberSince;

  factory HubAccount.fromJson(Map<String, dynamic> json) => HubAccount(
    displayName: json['display_name'] as String? ?? '',
    email: json['email'] as String? ?? '',
    authMethod: json['auth_method'] as String? ?? 'email',
    avatarUrl: json['avatar_url'] as String?,
    memberSince: _date(json['member_since']) ?? DateTime.now(),
  );
}

class HubPlan {
  const HubPlan({required this.isPro, this.source, this.proUntil});

  final bool isPro;

  /// `app_store` | `google_play` | `stripe` | `invite`; null on Free.
  final String? source;
  final DateTime? proUntil;

  factory HubPlan.fromJson(Map<String, dynamic> json) => HubPlan(
    isPro: json['is_pro'] as bool? ?? false,
    source: json['source'] as String?,
    proUntil: _date(json['pro_until']),
  );
}

class ProfileHub {
  const ProfileHub({
    required this.account,
    required this.plan,
    required this.percentComplete,
    required this.style,
    required this.measurementsAdded,
    this.measurementsComplete = false,
    this.useMeasurementsForFit = false,
    required this.settings,
    required this.referralActivated,
    required this.referralInCycle,
    required this.referralGoal,
    this.nextNudge,
  });

  final HubAccount account;
  final HubPlan plan;
  final int percentComplete;
  final String? nextNudge;
  final StyleProfile style;
  final int measurementsAdded;

  /// Height, shoulders, chest, waist and hips are all saved.
  final bool measurementsComplete;

  /// The user let outfits and the stylist use a rough fit summary.
  final bool useMeasurementsForFit;
  final AppSettings settings;
  final int referralActivated;
  final int referralInCycle;
  final int referralGoal;

  factory ProfileHub.fromJson(Map<String, dynamic> json) {
    final referral =
        (json['referral'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ProfileHub(
      account: HubAccount.fromJson(
        (json['account'] as Map).cast<String, dynamic>(),
      ),
      plan: HubPlan.fromJson((json['plan'] as Map).cast<String, dynamic>()),
      percentComplete: json['percent_complete'] as int? ?? 0,
      nextNudge: json['next_nudge'] as String?,
      style: StyleProfile.fromJson(
        (json['style'] as Map).cast<String, dynamic>(),
      ),
      measurementsAdded: json['measurements_added'] as int? ?? 0,
      measurementsComplete: json['measurements_complete'] as bool? ?? false,
      useMeasurementsForFit:
          json['use_measurements_for_fit'] as bool? ?? false,
      settings: AppSettings.fromJson(
        (json['settings'] as Map).cast<String, dynamic>(),
      ),
      referralActivated: referral['activated'] as int? ?? 0,
      referralInCycle: referral['in_cycle'] as int? ?? 0,
      referralGoal: referral['goal'] as int? ?? 10,
    );
  }
}
