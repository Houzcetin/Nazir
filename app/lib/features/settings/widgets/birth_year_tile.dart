import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/app_card.dart';
import '../../../data/profile_repository.dart';
import '../../../data/providers.dart';

/// Optional birth year for the cardio fitness estimate on Today.
class BirthYearTile extends ConsumerWidget {
  const BirthYearTile({super.key, required this.enabled});
  final bool enabled;

  static const explanation =
      'Only used for your cardio fitness (VO2 max): to estimate it when Fitbit '
      'has no value and to compare it with norms for your age.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final year = ref.watch(profileProvider).value?.birthYear;
    return AppCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        key: const Key('birth-year-tile'),
        leading: const Icon(Icons.cake_outlined),
        title: Text(year == null ? 'Birth year' : 'Birth year: $year'),
        subtitle: const Text(explanation),
        trailing: const Icon(Icons.chevron_right),
        enabled: enabled,
        onTap: enabled ? () => _edit(context, ref, year) : null,
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, int? current) async {
    final result = await showDialog<_BirthYearChoice>(
      context: context,
      builder: (_) => _BirthYearDialog(current: current),
    );
    if (result == null || !context.mounted) return;
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(profileRepositoryProvider).setBirthYear(userId, result.year);
      ref.invalidate(profileProvider);
      messenger.showSnackBar(SnackBar(
        content: Text(result.year == null ? 'Birth year removed.' : 'Birth year saved.'),
      ));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save your birth year. Please try again.')),
      );
    }
  }
}

class _BirthYearChoice {
  const _BirthYearChoice(this.year);
  final int? year;
}

class _BirthYearDialog extends StatefulWidget {
  const _BirthYearDialog({this.current});
  final int? current;

  @override
  State<_BirthYearDialog> createState() => _BirthYearDialogState();
}

class _BirthYearDialogState extends State<_BirthYearDialog> {
  late final _controller = TextEditingController(text: widget.current?.toString() ?? '');
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final year = int.tryParse(_controller.text.trim());
    if (year == null || year < minBirthYear || year > maxBirthYear) {
      setState(() => _error = 'Enter a year between $minBirthYear and $maxBirthYear.');
      return;
    }
    Navigator.of(context).pop(_BirthYearChoice(year));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Birth year'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(BirthYearTile.explanation),
        const SizedBox(height: 12),
        TextField(
          key: const Key('birth-year-field'),
          controller: _controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4),
          ],
          decoration: InputDecoration(hintText: 'e.g. 1998', errorText: _error),
          onSubmitted: (_) => _save(),
        ),
      ],
    ),
    actions: [
      if (widget.current != null)
        TextButton(
          onPressed: () => Navigator.of(context).pop(const _BirthYearChoice(null)),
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
