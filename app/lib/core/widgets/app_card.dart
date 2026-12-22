import 'package:flutter/material.dart';

import '../theme.dart';

/// A bordered surface card with no outer margin. Tappable when [onTap] is set.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(AppSpace.l),
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: onTap == null
        ? Padding(padding: padding, child: child)
        : InkWell(
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
  );
}

/// A small condensed label in capitals above a group of cards or rows.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    label: text,
    child: ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, AppSpace.s, 4, AppSpace.s),
        child: Text(
          text.toUpperCase(),
          style: AppType.label(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    ),
  );
}

/// A metric's name as a small coloured square and a condensed label.
class MetricLabel extends StatelessWidget {
  const MetricLabel({super.key, required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
      ),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppType.label(size: 15, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    ],
  );
}

/// A rounded square holding a metric icon on its tint.
class MetricIcon extends StatelessWidget {
  const MetricIcon({
    super.key,
    required this.icon,
    required this.color,
    required this.tint,
    this.size = 36,
  });
  final IconData icon;
  final Color color, tint;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: tint,
      borderRadius: BorderRadius.circular(size / 3),
    ),
    child: Icon(icon, size: size / 2, color: color),
  );
}
