import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../onboarding/models/blueprint_options.dart';
import '../../onboarding/models/body_shapes.dart';
import '../../onboarding/models/skin_shades.dart';
import '../models/profile_hub.dart';
import '../profile_labels.dart';
import 'hub_widgets.dart';
import 'profile_edit_sheet.dart';
import '../../../shared/widgets/app_switch.dart';

/// The profile hub's About You / Your Style edit sheets
/// (`handoff/Profile_Settings/profile_edit_*`), in the Style Blueprint's
/// vocabulary. Each resolves to true when it saved.
class ProfileEditSheets {
  ProfileEditSheets._();

  static Future<bool?> _open(BuildContext context, Widget sheet) =>
      AppBottomSheet.show<bool>(context, builder: (_) => sheet);

  static Future<bool?> gender(BuildContext c, WidgetRef ref, StyleProfile p) =>
      _open(
        c,
        _ChoiceSheet(
          title: 'Gender',
          subtitle: 'Who your stylist shops and styles for.',
          fields: const ['shopping_style'],
          profile: p,
          sections: [
            _Section.single(
              key: 'shopping_style',
              options: [
                for (final (v, l) in blueprintShoppingStyles) _Opt(v, l),
              ],
              current: p.shoppingStyle,
            ),
          ],
        ),
      );

  static Future<bool?> age(BuildContext c, WidgetRef ref, StyleProfile p) =>
      _open(
        c,
        _ChoiceSheet(
          title: 'Age range',
          subtitle:
              'Helps your stylist pitch cuts and trends at the right level.',
          fields: const ['age_range'],
          profile: p,
          sections: [
            _Section.single(
              key: 'age_range',
              options: [
                for (final (v, l) in blueprintAgeRanges)
                  _Opt(v ?? 'prefer_not_to_say', l),
              ],
              current: p.ageRange,
            ),
          ],
        ),
      );

  static Future<bool?> bodyShape(
    BuildContext c,
    WidgetRef ref,
    StyleProfile p, {
    required VoidCallback onHelp,
  }) => _open(
    c,
    _ChoiceSheet(
      title: 'Body shape',
      subtitle: 'Your stylist uses this to suggest cuts that flatter you.',
      fields: const ['body_shape'],
      profile: p,
      sections: [
        _Section.single(
          key: 'body_shape',
          options: [
            for (final o in bodyShapesFor(bodyShapeSetFor(p.shoppingStyle)))
              _Opt(o.value, o.label, detail: o.description),
          ],
          current: p.bodyShape,
        ),
      ],
      footer: _HelpLink(
        title: 'Not sure? Help me figure it out',
        detail: 'Add your measurements and we’ll work it out',
        onTap: () {
          onHelp();
        },
      ),
    ),
  );

  static Future<bool?> styles(BuildContext c, WidgetRef ref, StyleProfile p) =>
      _open(
        c,
        _ChoiceSheet(
          title: 'Styles',
          subtitle:
              'The looks you gravitate to. Pick as many as feel like you.',
          fields: const ['style_aesthetics'],
          profile: p,
          sections: [
            _Section.multi(
              key: 'style_aesthetics',
              options: [
                for (final a in ProfileLabels.aesthetics(p.shoppingStyle))
                  _Opt(a.value, a.label),
              ],
              current: p.styleAesthetics,
              min: 1,
              max: 8,
            ),
          ],
        ),
      );

  static Future<bool?> colours(BuildContext c, WidgetRef ref, StyleProfile p) =>
      _open(
        c,
        _ChoiceSheet(
          title: 'Colours',
          subtitle: 'Select the palettes you naturally gravitate toward.',
          fields: const ['color_palettes'],
          profile: p,
          sections: [
            _Section.multi(
              key: 'color_palettes',
              options: [
                for (final o in blueprintPalettes)
                  _Opt(o.value, o.label, dots: o.dots),
              ],
              current: p.colorPalettes,
              min: 1,
              max: 6,
            ),
          ],
        ),
      );

  static Future<bool?> fit(BuildContext c, WidgetRef ref, StyleProfile p) =>
      _open(
        c,
        _ChoiceSheet(
          title: 'Fit preferences',
          subtitle: 'Define how closely tailored or relaxed your outfits feel.',
          fields: const ['fit_tops', 'fit_bottoms'],
          profile: p,
          sections: [
            _Section.single(
              heading: 'Tops & outerwear',
              key: 'fit_tops',
              options: [
                for (final (v, l) in ProfileLabels.fitTops(p.shoppingStyle))
                  _Opt(v, l),
              ],
              current: p.fitTops,
            ),
            _Section.single(
              heading: 'Trousers & bottoms',
              key: 'fit_bottoms',
              options: [
                for (final (v, l) in ProfileLabels.fitBottoms(p.shoppingStyle))
                  _Opt(v, l),
              ],
              current: p.fitBottoms,
            ),
          ],
        ),
      );

  static Future<bool?> accessories(
    BuildContext c,
    WidgetRef ref,
    StyleProfile p,
  ) => _open(
    c,
    _ChoiceSheet(
      title: 'Accessories',
      subtitle: 'How much your stylist adds to finish a look.',
      fields: const ['accessories'],
      profile: p,
      sections: [
        _Section.single(
          key: 'accessories',
          options: [
            for (final a in blueprintAccessories)
              _Opt(a.value, a.label, detail: a.badge),
          ],
          current: p.accessories,
        ),
      ],
    ),
  );

  static Future<bool?> budget(
    BuildContext c,
    WidgetRef ref,
    StyleProfile p,
  ) => _open(
    c,
    _ChoiceSheet(
      title: 'Your budget',
      subtitle:
          'What do you usually spend per item? Guides shopping picks and the Gap Analyzer.',
      fields: const ['budget_band', 'budget_filter', 'brand_tier'],
      profile: p,
      sections: [
        _Section.single(
          key: 'budget_band',
          options: [
            for (final b in ProfileLabels.budgetBands)
              _Opt(b.value, '${b.symbol}  ${b.label}', detail: b.detail),
          ],
          current: p.budgetBand,
        ),
        _Section.toggle(
          key: 'budget_filter',
          label: 'Show only items within my budget',
          detail: 'Filters out deals and recommendations above your range',
          current: p.budgetFilter,
        ),
        _Section.single(
          heading: 'Brands you buy',
          key: 'brand_tier',
          options: [
            for (final b in blueprintBrandTiers)
              _Opt(b.value, b.label, detail: b.price),
          ],
          current: p.brandTier,
        ),
      ],
    ),
  );

  static Future<bool?> work(
    BuildContext c,
    WidgetRef ref,
    StyleProfile p,
  ) => _open(
    c,
    _ChoiceSheet(
      title: 'Work and dress code',
      subtitle:
          'Helps your stylist align Monday–Friday outfits with your office culture.',
      fields: const ['occupations', 'dress_code'],
      profile: p,
      sections: [
        _Section.multi(
          heading: 'What you do',
          key: 'occupations',
          options: [
            for (final o in blueprintOccupations) _Opt(o.value, o.label),
          ],
          current: p.occupations,
          min: 1,
          max: 2,
          exclusive: const {'not_working'},
        ),
        _Section.single(
          heading: 'Dress code level',
          key: 'dress_code',
          options: [
            for (final o in blueprintDressCodes) _Opt(o.value, o.label),
          ],
          current: p.dressCode,
          hiddenWhen: ('occupations', 'not_working'),
        ),
      ],
      extraForOther: p.occupationOther,
    ),
  );

  static Future<bool?> goals(BuildContext c, WidgetRef ref, StyleProfile p) =>
      _open(
        c,
        _ChoiceSheet(
          title: 'Goals',
          subtitle: 'What you want your wardrobe to do for you.',
          fields: const ['three_month_feelings', 'style_goals'],
          profile: p,
          sections: [
            _Section.multi(
              heading: 'In three months I want to feel',
              key: 'three_month_feelings',
              options: [
                for (final (v, l) in blueprintThreeMonthFeelings) _Opt(v, l),
              ],
              current: p.threeMonthFeelings,
              min: 1,
              max: 4,
            ),
            _Section.multi(
              heading: 'Style goals',
              key: 'style_goals',
              options: [for (final (v, l) in blueprintStyleGoals) _Opt(v, l)],
              current: p.styleGoals,
              min: 1,
              max: 10,
            ),
          ],
        ),
      );

  static Future<bool?> skinTone(
    BuildContext c,
    WidgetRef ref,
    StyleProfile p,
  ) => _open(c, _SkinToneSheet(profile: p));

  static Future<bool?> sizes(BuildContext c, WidgetRef ref, StyleProfile p) =>
      _open(c, _SizesSheet(profile: p));
}

// ─── Generic choice sheet ───────────────────────────────────────────────────

class _Opt {
  const _Opt(this.value, this.label, {this.detail, this.dots});

  final String value;
  final String label;
  final String? detail;
  final List<Color>? dots;
}

enum _Kind { single, multi, toggle }

class _Section {
  const _Section._({
    required this.kind,
    required this.key,
    this.heading,
    this.options = const [],
    this.current,
    this.min = 0,
    this.max = 99,
    this.exclusive = const {},
    this.label,
    this.detail,
    this.hiddenWhen,
  });

  factory _Section.single({
    required String key,
    required List<_Opt> options,
    String? current,
    String? heading,
    (String, String)? hiddenWhen,
  }) => _Section._(
    kind: _Kind.single,
    key: key,
    heading: heading,
    options: options,
    current: current,
    hiddenWhen: hiddenWhen,
  );

  factory _Section.multi({
    required String key,
    required List<_Opt> options,
    required List<String> current,
    String? heading,
    int min = 0,
    int max = 99,
    Set<String> exclusive = const {},
  }) => _Section._(
    kind: _Kind.multi,
    key: key,
    heading: heading,
    options: options,
    current: current,
    min: min,
    max: max,
    exclusive: exclusive,
  );

  factory _Section.toggle({
    required String key,
    required String label,
    String? detail,
    required bool current,
  }) => _Section._(
    kind: _Kind.toggle,
    key: key,
    label: label,
    detail: detail,
    current: current,
  );

  final _Kind kind;
  final String key;
  final String? heading;
  final List<_Opt> options;
  final Object? current; // String? | List<String> | bool
  final int min;
  final int max;

  /// Values that can't be combined with others ("Not currently working").
  final Set<String> exclusive;
  final String? label;
  final String? detail;

  /// Hide this section while another section ([key], [value]) holds value.
  final (String, String)? hiddenWhen;
}

class _ChoiceSheet extends ConsumerStatefulWidget {
  const _ChoiceSheet({
    required this.title,
    required this.subtitle,
    required this.fields,
    required this.profile,
    required this.sections,
    this.footer,
    this.extraForOther,
  });

  final String title;
  final String subtitle;
  final List<String> fields;
  final StyleProfile profile;
  final List<_Section> sections;
  final Widget? footer;

  /// Work sheet: the "Other" occupation's own words.
  final String? extraForOther;

  @override
  ConsumerState<_ChoiceSheet> createState() => _ChoiceSheetState();
}

class _ChoiceSheetState extends ConsumerState<_ChoiceSheet> {
  late final Map<String, Object?> _values = {
    for (final s in widget.sections)
      s.key: s.current is List
          ? [...(s.current as List).cast<String>()]
          : s.current,
  };
  late final _other = TextEditingController(text: widget.extraForOther ?? '');
  late final String _initial = _snapshot();

  String _snapshot() => '${jsonEncode(_values)}|${_other.text.trim()}';

  bool get _dirty => _snapshot() != _initial;

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  bool _hidden(_Section s) {
    final rule = s.hiddenWhen;
    if (rule == null) return false;
    final v = _values[rule.$1];
    return v is List ? v.contains(rule.$2) : v == rule.$2;
  }

  bool get _valid {
    for (final s in widget.sections) {
      if (_hidden(s)) continue;
      final v = _values[s.key];
      if (s.kind == _Kind.multi && (v as List).length < s.min) return false;
      if (s.kind == _Kind.single && v == null && widget.sections.length == 1) {
        return false;
      }
    }
    final occ = _values['occupations'];
    if (occ is List && occ.contains('other') && _other.text.trim().isEmpty) {
      return false;
    }
    return true;
  }

  Map<String, dynamic> get _changes {
    final out = <String, dynamic>{};
    for (final s in widget.sections) {
      final v = _values[s.key];
      // Nothing picked in an optional section: leave the stored answer.
      if (_hidden(s) || v == null) continue;
      out[s.key] = v;
    }
    final occ = _values['occupations'];
    if (occ is List && occ.contains('other')) {
      out['occupation_other'] = _other.text.trim();
    }
    return out;
  }

  void _toggleMulti(_Section s, String value) {
    final list = (_values[s.key] as List<String>);
    setState(() {
      if (list.contains(value)) {
        list.remove(value);
      } else if (s.exclusive.contains(value)) {
        list
          ..clear()
          ..add(value);
      } else {
        list.removeWhere(s.exclusive.contains);
        if (list.length >= s.max) list.removeAt(0);
        list.add(value);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ProfileEditSheet(
      title: widget.title,
      subtitle: widget.subtitle,
      lastChanged: widget.profile.lastChanged(widget.fields),
      canSave: _valid,
      dirty: _dirty,
      onSave: (c) => saveStyleChanges(c, _changes),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final s in widget.sections)
            if (!_hidden(s)) ...[
              if (s.heading != null) SheetHeading(s.heading!),
              ..._sectionBody(s),
            ],
          if ((_values['occupations'] as List?)?.contains('other') ?? false)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: _other,
                maxLength: 40,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Your occupation'),
              ),
            ),
          ?widget.footer,
        ],
      ),
    );
  }

  List<Widget> _sectionBody(_Section s) {
    switch (s.kind) {
      case _Kind.toggle:
        return [
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.colors.ivoryDim,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.label!, style: HubText.title(context)),
                      if (s.detail != null)
                        Text(s.detail!, style: HubText.subtitle(context)),
                    ],
                  ),
                ),
                AppSwitch(
                  value: _values[s.key] as bool? ?? false,
                  onChanged: (v) => setState(() => _values[s.key] = v),
                ),
              ],
            ),
          ),
        ];
      case _Kind.single:
        return [
          for (final o in s.options)
            OptionCard(
              label: o.label,
              detail: o.detail,
              leading: o.dots == null ? null : _Dots(o.dots!),
              selected: _values[s.key] == o.value,
              current: s.current == o.value,
              onTap: () => setState(() => _values[s.key] = o.value),
            ),
        ];
      case _Kind.multi:
        final picked = _values[s.key] as List<String>;
        return [
          for (final o in s.options)
            OptionCard(
              label: o.label,
              detail: o.detail,
              leading: o.dots == null ? null : _Dots(o.dots!),
              multi: true,
              selected: picked.contains(o.value),
              current: (s.current as List).contains(o.value),
              onTap: () => _toggleMulti(s, o.value),
            ),
        ];
    }
  }
}

class _Dots extends StatelessWidget {
  const _Dots(this.colors);

  final List<Color> colors;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 44,
    height: 20,
    child: Stack(
      children: [
        for (var i = 0; i < colors.length; i++)
          Positioned(
            left: i * 12.0,
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: colors[i],
                shape: BoxShape.circle,
                border: Border.all(color: context.colors.white, width: 1.5),
              ),
            ),
          ),
      ],
    ),
  );
}

class _HelpLink extends StatelessWidget {
  const _HelpLink({
    required this.title,
    required this.detail,
    required this.onTap,
  });

  final String title;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.ivoryDim,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        // Close this sheet (its own navigator — the hub's context would pop
        // the tab instead), then go.
        Navigator.of(context).pop(false);
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.help_outline, color: context.colors.espressoDark),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: HubText.title(context)),
                  Text(detail, style: HubText.subtitle(context)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: context.colors.inkSoft),
          ],
        ),
      ),
    ),
  );
}

// ─── Skin tone ──────────────────────────────────────────────────────────────

class _SkinToneSheet extends ConsumerStatefulWidget {
  const _SkinToneSheet({required this.profile});

  final StyleProfile profile;

  @override
  ConsumerState<_SkinToneSheet> createState() => _SkinToneSheetState();
}

class _SkinToneSheetState extends ConsumerState<_SkinToneSheet> {
  late int? _shade = widget.profile.skinShade;
  late String? _undertone = widget.profile.undertone;

  @override
  Widget build(BuildContext context) {
    return ProfileEditSheet(
      title: 'Skin tone and undertone',
      subtitle: 'Helps your stylist calibrate palette contrast and harmony.',
      lastChanged: widget.profile.lastChanged(const [
        'skin_shade',
        'undertone',
      ]),
      canSave: _shade != null && _undertone != null,
      dirty:
          _shade != widget.profile.skinShade ||
          _undertone != widget.profile.undertone,
      onSave: (c) =>
          saveStyleChanges(c, {'skin_shade': _shade, 'undertone': _undertone}),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHeading('Skin tone · Monk scale'),
          Wrap(
            spacing: 10,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: [
              for (final s in skinShades)
                GestureDetector(
                  onTap: () => setState(() => _shade = s.number),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: s.color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _shade == s.number
                                ? context.colors.espresso
                                : context.colors.taupeSoft,
                            width: _shade == s.number ? 3 : 1,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tone ${s.number}',
                        style: HubText.subtitle(context),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const SheetHeading('Undertone'),
          for (final u in blueprintUndertones)
            OptionCard(
              label: u.label,
              detail: u.hint,
              leading: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: u.gradient),
                ),
              ),
              selected: _undertone == u.value,
              current: widget.profile.undertone == u.value,
              onTap: () => setState(() => _undertone = u.value),
            ),
        ],
      ),
    );
  }
}

// ─── Sizes ──────────────────────────────────────────────────────────────────

class _SizesSheet extends ConsumerStatefulWidget {
  const _SizesSheet({required this.profile});

  final StyleProfile profile;

  @override
  ConsumerState<_SizesSheet> createState() => _SizesSheetState();
}

class _SizesSheetState extends ConsumerState<_SizesSheet> {
  late final _tops = TextEditingController(text: widget.profile.sizes.tops);
  late final _bottoms = TextEditingController(
    text: widget.profile.sizes.bottoms,
  );
  late final _dresses = TextEditingController(
    text: widget.profile.sizes.dresses,
  );
  late final _shoes = TextEditingController(text: widget.profile.sizes.shoes);

  bool get _dirty {
    String norm(String? v) => (v ?? '').trim();
    final s = widget.profile.sizes;
    return norm(_tops.text) != norm(s.tops) ||
        norm(_bottoms.text) != norm(s.bottoms) ||
        norm(_dresses.text) != norm(s.dresses) ||
        norm(_shoes.text) != norm(s.shoes);
  }

  @override
  void dispose() {
    for (final c in [_tops, _bottoms, _dresses, _shoes]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(String label, String hint, TextEditingController c) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: c,
      maxLength: 12,
      onChanged: (_) => setState(() {}),
      textCapitalization: TextCapitalization.characters,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        counterText: '',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final womens = widget.profile.shoppingStyle != 'mens';
    return ProfileEditSheet(
      title: 'Sizes',
      subtitle: 'The sizes you usually buy — used for fit and shopping picks.',
      lastChanged: widget.profile.lastChanged(const ['sizes']),
      dirty: _dirty,
      onSave: (c) => saveStyleChanges(c, {
        'sizes': Sizes(
          tops: _tops.text,
          bottoms: _bottoms.text,
          dresses: _dresses.text,
          shoes: _shoes.text,
        ).toJson(),
      }),
      child: Column(
        children: [
          _field('Tops', 'e.g. S, M, 38', _tops),
          _field('Bottoms', 'e.g. 28, 30x32, M', _bottoms),
          if (womens) _field('Dresses', 'e.g. 6, S', _dresses),
          _field('Shoes', 'e.g. 8, 42', _shoes),
        ],
      ),
    );
  }
}
