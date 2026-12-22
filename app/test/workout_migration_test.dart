import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the baseline schema keeps an upper bound on each workout total', () {
    final sql = File(
      '../supabase/migrations/20261222000000_initial_schema.sql',
    ).readAsStringSync().toLowerCase();
    for (final (column, bound) in [
      ('distance_m', 1000000),
      ('calories', 50000),
      ('steps', 500000),
    ]) {
      final definition = RegExp(
        'constraint workouts_${column}_upper_bound\\s+check\\s*'
        '\\(\\(+$column\\s*<=\\s*\\(?$bound\\b[^,;]*',
      ).firstMatch(sql);
      expect(definition, isNotNull, reason: '$column must have an upper bound');
      expect(definition!.group(0), isNot(contains('not valid')));
    }
  });
}
