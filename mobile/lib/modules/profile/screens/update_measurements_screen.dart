import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/providers/network_provider.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/units.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../../onboarding/models/body_shapes.dart';
import '../../onboarding/models/measurements_draft.dart';
import '../profile_hub_service.dart';
import '../profile_service.dart';
import '../widgets/hub_widgets.dart';

/// Update Measurements (`handoff/Profile_Settings/update_measurements_zoura`):
/// the eight measurements in both units — height, chest, waist and hips
/// asked for first — edited one at a time and saved together
/// (`PATCH /profile/measurements`: only what changed). Values are held in
/// metric; the cm/in toggle only changes how they're shown and entered.
class UpdateMeasurementsScreen extends ConsumerStatefulWidget {
  static const path = 'measurements';
  static const name = 'profile_update_measurements';

  const UpdateMeasurementsScreen({super.key});

  @override
  ConsumerState<UpdateMeasurementsScreen> createState() =>
      _UpdateMeasurementsScreenState();
}

typedef _Spec = ({
  MeasurementField field,
  String label,
  bool required,
  String apiKey,
  String how,
});

const _specs = <_Spec>[
  (
    field: MeasurementField.height,
    label: 'Height',
    required: true,
    apiKey: 'height_cm',
    how:
        'Stand straight against a wall, heels together, no shoes. Mark the top of your head and measure to the floor.',
  ),
  (
    field: MeasurementField.weight,
    label: 'Weight',
    required: false,
    apiKey: 'weight_kg',
    how: 'Weigh yourself in the morning, before eating, in light clothing.',
  ),
  (
    field: MeasurementField.chest,
    label: 'Chest',
    required: true,
    apiKey: 'chest_cm',
    how:
        'Wrap the tape around the fullest part of your chest, under the arms, keeping it level.',
  ),
  (
    field: MeasurementField.waist,
    label: 'Waist',
    required: true,
    apiKey: 'waist_cm',
    how:
        'Measure around your natural waist — the narrowest part, just above the belly button. Breathe out normally.',
  ),
  (
    field: MeasurementField.hips,
    label: 'Hips',
    required: true,
    apiKey: 'hips_cm',
    how:
        'Stand with feet together and wrap the tape around the fullest part of your hips and seat.',
  ),
  (
    field: MeasurementField.shoulders,
    label: 'Shoulders',
    required: false,
    apiKey: 'shoulders_cm',
    how: 'Measure across your back from the edge of one shoulder to the other.',
  ),
  (
    field: MeasurementField.inseam,
    label: 'Inseam',
    required: false,
    apiKey: 'inseam_cm',
    how:
        'Measure from the crotch down the inside of your leg to the floor, without shoes.',
  ),
  (
    field: MeasurementField.thigh,
    label: 'Thigh',
    required: false,
    apiKey: 'thigh_cm',
    how:
        'Wrap the tape around the fullest part of one thigh, just below the crotch.',
  ),
];

class _UpdateMeasurementsScreenState
    extends ConsumerState<UpdateMeasurementsScreen> {
  MeasurementsDraft? _saved;
  MeasurementsDraft? _draft;
  bool _imperial = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final hub = await ref.read(profileHubProvider.future);
      final m = await ref.read(profileServiceProvider).getMeasurements();
      if (!mounted) return;
      setState(() {
        _saved = m ?? const MeasurementsDraft();
        _draft = _saved;
        _imperial = (m?.unitSystem ?? hub.settings.unitSystem) == 'imperial';
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.message;
        });
      }
    }
  }

  Map<String, dynamic> get _changes {
    final out = <String, dynamic>{};
    for (final s in _specs) {
      final now = _draft?.get(s.field);
      if (now != _saved?.get(s.field)) out[s.apiKey] = now;
    }
    if (out.isNotEmpty || (_saved?.unitSystem == 'imperial') != _imperial) {
      out['unit_system'] = _imperial ? 'imperial' : 'metric';
    }
    return out;
  }

  Future<void> _save() async {
    final changes = _changes;
    if (changes.isEmpty) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(dioProvider)
          .patch<void>('/profile/measurements', data: changes);
      ref.invalidate(profileHubProvider);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saved = _draft;
      });
      showDrapeToast(context, 'Measurements synced');
    } on DioException catch (e) {
      final err = ApiException.fromDio(e);
      if (mounted) {
        setState(() {
          _saving = false;
          _error = err.code == 'network' || err.code == 'timeout'
              ? "Couldn't save. Your changes are kept."
              : err.message;
        });
      }
    }
  }

  String _show(_Spec s, double? metric) {
    if (metric == null) return '';
    if (s.field == MeasurementField.weight) {
      return '${kgToLbs(metric).round()} lbs · ${metric.round()} kg';
    }
    final inches = cmToIn(metric);
    if (s.field == MeasurementField.height) {
      final feet = inches ~/ 12;
      final rest = (inches - feet * 12).round();
      return '$feet′$rest″ · ${metric.round()} cm';
    }
    return '${inches.round()}″ · ${metric.round()} cm';
  }

  Future<void> _edit(_Spec s) async {
    final current = _draft?.get(s.field);
    final weight = s.field == MeasurementField.weight;
    final unit = weight
        ? (_imperial ? 'lbs' : 'kg')
        : (_imperial ? 'in' : 'cm');
    double toShown(double metric) => weight
        ? (_imperial ? kgToLbs(metric) : metric)
        : (_imperial ? cmToIn(metric) : metric);
    double toMetric(double shown) => weight
        ? (_imperial ? lbsToKg(shown) : shown)
        : (_imperial ? inToCm(shown) : shown);

    final result = await AppBottomSheet.show<double?>(
      context,
      builder: (_) => _ValueSheet(
        label: s.label,
        unit: unit,
        initial: current == null ? null : formatMeasurement(toShown(current)),
        optional: !s.required,
      ),
    );
    if (result == null) return;
    setState(() {
      _draft = _draft!.setField(
        s.field,
        result.isNaN ? null : toMetric(result),
      );
    });
  }

  void _how(_Spec s) => AppBottomSheet.show<void>(
    context,
    builder: (_) => AppBottomSheet(
      title: 'How to measure: ${s.label.toLowerCase()}',
      child: Text(
        s.how,
        style: HubText.title(
          context,
        ).copyWith(fontWeight: FontWeight.w400, fontSize: 15),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final hub = ref.watch(profileHubProvider).valueOrNull;
    final draft = _draft;
    final added = draft == null
        ? 0
        : _specs.where((s) => draft.get(s.field) != null).length;
    final coreMissing =
        draft != null &&
        _specs.any((s) => s.required && draft.get(s.field) == null);
    return Scaffold(
      backgroundColor: AppColors.ivory,
      appBar: AppBar(
        backgroundColor: AppColors.ivory,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Update Measurements',
          style: HubText.title(context).copyWith(fontSize: 17),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: HubMiniToggle(
              options: const [('metric', 'cm'), ('imperial', 'in')],
              selected: _imperial ? 'imperial' : 'metric',
              onSelected: (v) => setState(() => _imperial = v == 'imperial'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 56,
            child: FilledButton(
              onPressed: _loading || _saving ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.espressoDark,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.white,
                      ),
                    )
                  : const Text('Save Measurements'),
            ),
          ),
        ),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.espresso),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                if (coreMissing) ...[
                  const _Nudge(),
                  const SizedBox(height: 16),
                ],
                _CalibrationCard(
                  shape: hub?.style.bodyShape,
                  shoppingStyle: hub?.style.shoppingStyle,
                  added: added,
                ),
                const SizedBox(height: 20),
                Text(
                  'Your Body Profile',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Tap any measurement to update.',
                  style: HubText.subtitle(context).copyWith(fontSize: 13),
                ),
                const SizedBox(height: 14),
                if (_error != null) ...[
                  _ErrorBanner(
                    message: _error!,
                    onRetry: draft == null ? _load : _save,
                  ),
                  const SizedBox(height: 12),
                ],
                if (draft != null)
                  for (final s in _specs)
                    _MeasurementCard(
                      label: s.label,
                      required: s.required,
                      value: _show(s, draft.get(s.field)),
                      onEdit: () => _edit(s),
                      onHow: () => _how(s),
                    ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.lock_outline,
                      size: 14,
                      color: AppColors.inkSoft,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Stored securely in Canada, encrypted. 🇨🇦',
                        style: HubText.subtitle(context),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _Nudge extends StatelessWidget {
  const _Nudge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF4EE),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: const BoxDecoration(
            color: AppColors.tanFixed,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.auto_awesome,
            size: 16,
            color: AppColors.espressoDark,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add height, chest, waist and hips for the best fit.',
                style: HubText.title(context),
              ),
              const SizedBox(height: 2),
              Text(
                'Your stylist uses them for cuts and sizing advice.',
                style: HubText.subtitle(context),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _CalibrationCard extends StatelessWidget {
  const _CalibrationCard({
    required this.shape,
    required this.shoppingStyle,
    required this.added,
  });

  final String? shape;
  final String? shoppingStyle;
  final int added;

  @override
  Widget build(BuildContext context) {
    final set = bodyShapeSetFor(shoppingStyle);
    final label = bodyShapeLabel(shape, shoppingStyle);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.ivoryWarm,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            width: 120,
            height: 110,
            decoration: BoxDecoration(
              color: AppColors.ivoryDim,
              borderRadius: BorderRadius.circular(16),
            ),
            padding: const EdgeInsets.all(10),
            child: shape == null
                ? const Icon(
                    Icons.accessibility_new,
                    size: 56,
                    color: AppColors.taupe,
                  )
                : SvgPicture.asset(bodyShapeFigure(set, shape!)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('CALIBRATION', style: HubText.sectionLabel(context)),
                const SizedBox(height: 2),
                Text(
                  label ?? 'Shape not set',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontStyle: FontStyle.italic,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.ivoryDim,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$added of 8 added',
                    style: HubText.subtitle(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MeasurementCard extends StatelessWidget {
  const _MeasurementCard({
    required this.label,
    required this.required,
    required this.value,
    required this.onEdit,
    required this.onHow,
  });

  final String label;
  final bool required;
  final String value;
  final VoidCallback onEdit;
  final VoidCallback onHow;

  @override
  Widget build(BuildContext context) {
    final empty = value.isEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
      decoration: BoxDecoration(
        color: empty ? AppColors.ivoryDim : AppColors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(label, style: HubText.title(context).copyWith(fontSize: 15)),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: required ? AppColors.tanFixed : AppColors.sand,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  required ? 'Required' : 'Optional',
                  style: HubText.subtitle(context).copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: required
                        ? AppColors.espressoDark
                        : AppColors.inkSoft,
                  ),
                ),
              ),
              const Spacer(),
              if (!empty) ...[
                Text(
                  value,
                  style: HubText.title(
                    context,
                  ).copyWith(fontSize: 14, fontWeight: FontWeight.w500),
                ),
                const SizedBox(width: 6),
                IconButton.filledTonal(
                  onPressed: onEdit,
                  tooltip: 'Edit $label',
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.ivoryWarm,
                  ),
                  icon: const Icon(
                    Icons.edit,
                    size: 16,
                    color: AppColors.espressoDark,
                  ),
                ),
              ] else
                TextButton.icon(
                  onPressed: onEdit,
                  style: TextButton.styleFrom(
                    backgroundColor: AppColors.tanFixed,
                    foregroundColor: AppColors.espressoDark,
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add'),
                ),
            ],
          ),
          GestureDetector(
            onTap: onHow,
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('How to measure →', style: HubText.subtitle(context)),
            ),
          ),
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
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
    decoration: BoxDecoration(
      color: AppColors.errorContainer,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.cloud_off,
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
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}

/// One measurement's value, in the unit shown. Pops the number, NaN to
/// clear an optional one, or null when cancelled.
class _ValueSheet extends StatefulWidget {
  const _ValueSheet({
    required this.label,
    required this.unit,
    required this.initial,
    required this.optional,
  });

  final String label;
  final String unit;
  final String? initial;
  final bool optional;

  @override
  State<_ValueSheet> createState() => _ValueSheetState();
}

class _ValueSheetState extends State<_ValueSheet> {
  late final _c = TextEditingController(text: widget.initial ?? '');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double? get _value => double.tryParse(_c.text.trim().replaceAll(',', '.'));

  @override
  Widget build(BuildContext context) {
    return AppBottomSheet(
      title: widget.label,
      actions: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _value == null || _value! <= 0
                  ? null
                  : () => Navigator.of(context).pop(_value),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.espresso,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('Done'),
            ),
          ),
          if (widget.optional && widget.initial != null)
            TextButton(
              onPressed: () => Navigator.of(context).pop(double.nan),
              child: const Text('Remove'),
            ),
        ],
      ),
      child: TextField(
        controller: _c,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
        ],
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: widget.label,
          suffixText: widget.unit,
        ),
      ),
    );
  }
}
