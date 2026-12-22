import 'package:flutter/material.dart';

import '../theme.dart';

/// "7 h 25 min" or "9,800 steps" with the numbers as stadium figures and the
/// units as small labels. The plain text stays the same for screen readers.
class BigValue extends StatelessWidget {
  const BigValue(this.text, {super.key, this.size = 40});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final parts = RegExp(r'[0-9][0-9,.]*|[^0-9]+').allMatches(text).map((m) => m[0]!);
    return Text.rich(
      TextSpan(children: [
        for (final part in parts)
          RegExp(r'^[0-9—]').hasMatch(part) || part == '—'
              ? TextSpan(text: part, style: AppType.number(size, color: scheme.onSurface))
              : TextSpan(text: part, style: AppType.label(size: size * 0.36, color: scheme.onSurfaceVariant)),
      ]),
      maxLines: 1,
    );
  }
}
