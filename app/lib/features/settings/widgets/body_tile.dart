import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/app_card.dart';
import '../../../data/profile_repository.dart';
import '../../../data/providers.dart';

/// Optional sex, height and weight for the cardio fitness estimate on Today.
class BodyTile extends ConsumerWidget {
  const BodyTile({super.key, required this.enabled});
  final bool enabled;

  static const explanation =
      'With your birth year, used only for your cardio fitness (VO2 max): to '
      'estimate it when Fitbit has no value and to compare it with norms for '
      'your age and sex.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final body = ref.watch(profileProvider).value?.body ?? const BodyDetails();
    return AppCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        key: const Key('body-tile'),
        leading: const Icon(Icons.accessibility_new),
        title: Text(body.isEmpty ? 'Sex, height and weight' : summary(body)),
        subtitle: const Text(explanation),
        trailing: const Icon(Icons.chevron_right),
        enabled: enabled,
        onTap: enabled ? () => _edit(context, ref, body) : null,
      ),
    );
  }

  /// "Female · 168 cm · 61.5 kg", leaving out what is not set.
  static String summary(BodyDetails body) => [
    ?body.sex?.label,
    if (body.heightCm != null) '${body.heightCm} cm',
    if (body.weightKg != null) '${_kg(body.weightKg!)} kg',
  ].join(' · ');

  Future<void> _edit(BuildContext context, WidgetRef ref, BodyDetails current) async {
    final result = await showDialog<BodyDetails>(
      context: context,
      builder: (_) => _BodyDialog(current: current),
    );
    if (result == null || !context.mounted) return;
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(profileRepositoryProvider).setBody(userId, result);
      ref.invalidate(profileProvider);
      messenger.showSnackBar(SnackBar(
        content: Text(result.isEmpty ? 'Body details removed.' : 'Body details saved.'),
      ));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save your body details. Please try again.')),
      );
    }
  }
}

String _kg(double kg) =>
    kg == kg.roundToDouble() ? kg.toInt().toString() : kg.toStringAsFixed(1);

class _BodyDialog extends StatefulWidget {
  const _BodyDialog({required this.current});
  final BodyDetails current;

  @override
  State<_BodyDialog> createState() => _BodyDialogState();
}

class _BodyDialogState extends State<_BodyDialog> {
  late Sex? _sex = widget.current.sex;
  late final _height = TextEditingController(text: widget.current.heightCm?.toString() ?? '');
  late final _weight = TextEditingController(
    text: widget.current.weightKg == null ? '' : _kg(widget.current.weightKg!),
  );
  String? _heightError, _weightError;

  @override
  void dispose() {
    _height.dispose();
    _weight.dispose();
    super.dispose();
  }

  void _save() {
    final heightText = _height.text.trim();
    final weightText = _weight.text.trim().replaceAll(',', '.');
    final height = heightText.isEmpty ? null : int.tryParse(heightText);
    final weight = weightText.isEmpty ? null : double.tryParse(weightText);
    final heightOk = heightText.isEmpty ||
        (height != null && height >= minHeightCm && height <= maxHeightCm);
    final weightOk = weightText.isEmpty ||
        (weight != null && weight >= minWeightKg && weight <= maxWeightKg);
    setState(() {
      _heightError = heightOk ? null : 'Enter a height between $minHeightCm and $maxHeightCm cm.';
      _weightError = weightOk
          ? null
          : 'Enter a weight between ${minWeightKg.toInt()} and ${maxWeightKg.toInt()} kg.';
    });
    if (!heightOk || !weightOk) return;
    Navigator.of(context).pop(BodyDetails(sex: _sex, heightCm: height, weightKg: weight));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Sex, height and weight'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(BodyTile.explanation),
          const SizedBox(height: 12),
          SegmentedButton<Sex>(
            key: const Key('sex-field'),
            segments: const [
              ButtonSegment(value: Sex.female, label: Text('Female')),
              ButtonSegment(value: Sex.male, label: Text('Male')),
            ],
            selected: {?_sex},
            emptySelectionAllowed: true,
            onSelectionChanged: (value) =>
                setState(() => _sex = value.isEmpty ? null : value.first),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('height-field'),
            controller: _height,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(3),
            ],
            decoration: InputDecoration(
              labelText: 'Height',
              suffixText: 'cm',
              errorText: _heightError,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('weight-field'),
            controller: _weight,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              LengthLimitingTextInputFormatter(5),
            ],
            decoration: InputDecoration(
              labelText: 'Weight',
              suffixText: 'kg',
              errorText: _weightError,
            ),
            onSubmitted: (_) => _save(),
          ),
        ],
      ),
    ),
    actions: [
      if (!widget.current.isEmpty)
        TextButton(
          onPressed: () => Navigator.of(context).pop(const BodyDetails()),
          child: const Text('Remove'),
        ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}
