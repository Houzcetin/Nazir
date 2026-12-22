/// The sexes published VO2 max norms are split by. Stored by [name] in
/// public.profiles.sex and public.fitness_tests.sex.
enum Sex {
  female('Female'),
  male('Male');

  const Sex(this.label);
  final String label;

  static Sex? fromCode(Object? code) =>
      values.where((sex) => sex.name == code).firstOrNull;
}
