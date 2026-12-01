import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/providers/network_provider.dart';
import '../../../shared/theme/app_palette.dart';
import '../../../shared/units.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../../shared/widgets/app_switch.dart';
import '../profile_service.dart';
import '../../onboarding/models/measurements_draft.dart';
import '../../onboarding/widgets/measurement_guide.dart';
import '../profile_hub_service.dart';
import 'hub_widgets.dart';
import 'profile_edit_sheet.dart';

/// Profile → Measurements (`handoff/Profile_Settings/update_measurements_zoura`)
/// as an edit sheet like the others: every measurement is an input field in
/// the unit shown (cm/in beside "Your body profile"), required ones first;
/// tapping a card (not its field) shows
/// the drawn guide, and Save — or closing the sheet — sends what changed
/// (`PATCH /profile/measurements`). Values are held in metric.
Future<void> showMeasurementsSheet(BuildContext context) =>
    AppBottomSheet.show<bool>(
      context,
      builder: (_) => const _MeasurementsSheet(),
    );

typedef _Spec = ({
  MeasurementField field,
  String label,
  bool required,
  String apiKey,
  double min,
  double max,
});

// Backend ranges (app/schemas/measurements.py), in cm / kg. Required = the
// five the fit profile reads (backend `REQUIRED_FIELDS`); the rest optional.
const _specs = <_Spec>[
  (
    field: MeasurementField.height,
    label: 'Height',
    required: true,
    apiKey: 'height_cm',
    min: 50,
    max: 250,
  ),
  (
    field: MeasurementField.shoulders,
    label: 'Shoulders',
    required: true,
    apiKey: 'shoulders_cm',
    min: 10,
    max: 250,
  ),
  (
    field: MeasurementField.chest,
    label: 'Chest',
    required: true,
    apiKey: 'chest_cm',
    min: 10,
    max: 250,
  ),
  (
    field: MeasurementField.waist,
    label: 'Waist',
    required: true,
    apiKey: 'waist_cm',
    min: 10,
    max: 250,
  ),
  (
    field: MeasurementField.hips,
    label: 'Hips',
    required: true,
    apiKey: 'hips_cm',
    min: 10,
    max: 250,
  ),
  (
    field: MeasurementField.weight,
    label: 'Weight',
    required: false,
    apiKey: 'weight_kg',
    min: 20,
    max: 300,
  ),
  (
    field: MeasurementField.inseam,
    label: 'Inseam',
    required: false,
    apiKey: 'inseam_cm',
    min: 10,
    max: 250,
  ),
  (
    field: MeasurementField.thigh,
    label: 'Thigh',
    required: false,
    apiKey: 'thigh_cm',
    min: 10,
    max: 250,
  ),
];

class _MeasurementsSheet extends ConsumerStatefulWidget {
  const _MeasurementsSheet();

  @override
  ConsumerState<_MeasurementsSheet> createState() => _MeasurementsSheetState();
}

class _MeasurementsSheetState extends ConsumerState<_MeasurementsSheet> {
  Map<MeasurementField, double> _saved = const {};
  String _savedUnits = 'metric';
  final _values = <MeasurementField, double?>{};
  bool _imperial = false;
  bool _loading = true;
  String? _loadError;

  // One field per measurement; height in imperial is feet + inches.
  final _c = {for (final s in _specs) s.field: TextEditingController()};
  final _heightIn = TextEditingController();

  @override
  void initState() {
    super.initState();
    // The hub fetches measurements as it loads, so they're normally here
    // already and the sheet opens filled in.
    final ready = ref.read(profileMeasurementsProvider);
    if (ready is AsyncData<MeasurementsDraft?>) {
      _apply(ready.value);
    } else {
      _load();
    }
  }

  void _apply(MeasurementsDraft? m) {
    final hub = ref.read(profileHubProvider).valueOrNull;
    _saved = Map.of(m?.values ?? const {});
    _savedUnits = m?.unitSystem ?? hub?.settings.unitSystem ?? 'metric';
    _imperial = _savedUnits == 'imperial';
    _values
      ..clear()
      ..addAll(_saved);
    _fillFields();
    _loading = false;
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    _heightIn.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      await ref.read(profileHubProvider.future);
      final m = await ref.read(profileMeasurementsProvider.future);
      if (!mounted) return;
      setState(() => _apply(m));
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = e.message;
        });
      }
    }
  }

  // ─── Units ────────────────────────────────────────────────────────────────

  bool _isWeight(MeasurementField f) => f == MeasurementField.weight;

  String _unit(MeasurementField f) =>
      _isWeight(f) ? (_imperial ? 'lbs' : 'kg') : (_imperial ? 'in' : 'cm');

  String _fmt(double v) =>
      formatMeasurement(double.parse(v.toStringAsFixed(1)));

  /// Writes the metric values into the fields, in the unit shown.
  void _fillFields() {
    for (final s in _specs) {
      final v = _values[s.field];
      final c = _c[s.field]!;
      if (v == null) {
        c.text = '';
        if (s.field == MeasurementField.height) _heightIn.text = '';
        continue;
      }
      if (!_imperial) {
        c.text = _fmt(v);
      } else if (_isWeight(s.field)) {
        c.text = '${kgToLbs(v).round()}';
      } else if (s.field == MeasurementField.height) {
        final total = cmToIn(v);
        var feet = total ~/ 12;
        var inches = (total - feet * 12).round();
        if (inches == 12) {
          feet += 1;
          inches = 0;
        }
        c.text = '$feet';
        _heightIn.text = '$inches';
      } else {
        c.text = _fmt(cmToIn(v));
      }
    }
  }

  /// Reads one field back to metric (null when empty or not a number).
  void _read(MeasurementField f) {
    double? n(String t) => double.tryParse(t.trim().replaceAll(',', '.'));
    final text = _c[f]!.text;
    double? metric;
    if (f == MeasurementField.height && _imperial) {
      final ft = n(text), inch = n(_heightIn.text);
      metric = ft == null && inch == null
          ? null
          : inToCm((ft ?? 0) * 12 + (inch ?? 0));
    } else {
      final v = n(text);
      metric = v == null
          ? null
          : (!_imperial ? v : (_isWeight(f) ? lbsToKg(v) : inToCm(v)));
    }
    setState(() => _values[f] = metric);
  }

  void _setUnits(bool imperial) {
    if (imperial == _imperial) return;
    setState(() {
      _imperial = imperial;
      _fillFields();
    });
  }

  // ─── Save ─────────────────────────────────────────────────────────────────

  bool _outOfRange(_Spec s) {
    final v = _values[s.field];
    return v != null && (v < s.min || v > s.max);
  }

  Map<String, dynamic> get _changes {
    final out = <String, dynamic>{};
    for (final s in _specs) {
      final now = _values[s.field];
      final was = _saved[s.field];
      final same = now == null
          ? was == null
          : (was != null && (now - was).abs() < 0.05);
      if (!same) {
        out[s.apiKey] = now == null
            ? null
            : double.parse(now.toStringAsFixed(1));
      }
    }
    final units = _imperial ? 'imperial' : 'metric';
    if (out.isNotEmpty || units != _savedUnits) out['unit_system'] = units;
    return out;
  }

  Future<String> _save(ProviderContainer c) async {
    final changes = _changes;
    if (changes.isEmpty) return 'Saved';
    try {
      await c
          .read(dioProvider)
          .patch<void>('/profile/measurements', data: changes);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
    c.invalidate(profileHubProvider);
    c.invalidate(profileMeasurementsProvider);
    return 'Measurements saved';
  }

  void _how(_Spec s) => AppBottomSheet.show<void>(
    context,
    builder: (_) => AppBottomSheet(
      title: 'How to measure: ${s.label.toLowerCase()}',
      child: MeasurementGuide(bodyPart: s.field.name),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final invalid = _specs.any(_outOfRange);
    return ProfileEditSheet(
      title: 'Measurements',
      subtitle: 'The five required ones give your stylist your shape.',
      dirty: !_loading && _changes.isNotEmpty,
      canSave: !_loading && _loadError == null && !invalid,
      onSave: _save,
      child: _loading
          ? Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: CircularProgressIndicator(color: context.colors.espresso),
              ),
            )
          : _loadError != null
          ? Column(
              children: [
                Text(_loadError!, textAlign: TextAlign.center),
                TextButton(onPressed: _load, child: const Text('Retry')),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(child: SheetHeading('Your body profile')),
                    HubMiniToggle(
                      options: const [('metric', 'cm'), ('imperial', 'in')],
                      selected: _imperial ? 'imperial' : 'metric',
                      onSelected: (v) async {
                        _setUnits(v == 'imperial');
                        return true; // a local switch: nothing to save
                      },
                    ),
                  ],
                ),
                const SheetHeading('Required'),
                for (final s in _specs.where((s) => s.required)) _row(s),
                const SheetHeading('Optional'),
                for (final s in _specs.where((s) => !s.required)) _row(s),
                const SheetHeading('Use for fit'),
                _fitConsentRow(),
              ],
            ),
    );
  }

  /// §5.5.1 consent (off by default): lets outfits and the stylist use a
  /// rough summary of the measurements. Saved straight away.
  bool? _fitConsent;

  Future<void> _setFitConsent(bool on) async {
    setState(() => _fitConsent = on);
    try {
      final user = await ref.read(currentUserProvider.future);
      await ref
          .read(dioProvider)
          .patch<void>(
            '/users/${user.id}',
            data: {'use_measurements_for_fit': on},
          );
      ref.invalidate(profileHubProvider);
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() => _fitConsent = !on);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ApiException.fromDio(e).message)),
      );
    }
  }

  Widget _fitConsentRow() {
    final saved =
        ref.watch(profileHubProvider).valueOrNull?.useMeasurementsForFit ??
        false;
    final on = _fitConsent ?? saved;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.taupeSoft),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Use my measurements for fit',
                  style: HubText.title(context).copyWith(fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  'Outfits and your stylist get only a rough shape — like '
                  '“tall, hourglass” — never your numbers.',
                  style: HubText.subtitle(context),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          AppSwitch(value: on, onChanged: _setFitConsent),
        ],
      ),
    );
  }

  Widget _row(_Spec s) {
    final bad = _outOfRange(s);
    InputDecoration deco(String suffix) => InputDecoration(
      isDense: true,
      // A suffix icon, not suffixText: suffixText hides while the field is
      // empty and unfocused, and the unit should always show.
      suffixIcon: Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Text(
          suffix,
          style: HubText.subtitle(context).copyWith(fontSize: 13),
        ),
      ),
      suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      filled: true,
      fillColor: context.colors.ivoryDim,
      contentPadding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: bad ? context.colors.error : Colors.transparent,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: bad ? context.colors.error : context.colors.sage),
      ),
    );
    Widget field(TextEditingController c, String suffix) => SizedBox(
      width: 92,
      child: TextField(
        controller: c,
        textAlign: TextAlign.end,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
        ],
        onChanged: (_) => _read(s.field),
        style: HubText.title(context).copyWith(fontSize: 15),
        decoration: deco(suffix),
      ),
    );
    final heightImperial = s.field == MeasurementField.height && _imperial;
    // Tapping the card shows how to measure; the input fields take their own
    // taps, so tapping one just edits the value.
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: context.colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: context.colors.taupeSoft),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _how(s),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.label,
                        style: HubText.title(context).copyWith(fontSize: 15),
                      ),
                    ),
                    if (heightImperial) ...[
                      field(_c[s.field]!, 'ft'),
                      const SizedBox(width: 6),
                      field(_heightIn, 'in'),
                    ] else
                      field(_c[s.field]!, _unit(s.field)),
                  ],
                ),
                if (bad)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'That doesn’t look right — check the value and unit.',
                      style: HubText.subtitle(
                        context,
                      ).copyWith(color: context.colors.error),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
