import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/game.dart';
import 'ozzie_painter.dart';

/// Whether Play's idle animations loop. Tests turn it off so frames settle.
final ambientMotionProvider = Provider<bool>((ref) => true);

/// Ozzie in a mood, animated while visible. With Reduce Motion (or when
/// [ambientMotionProvider] is off) he holds a still pose.
class OzzieView extends ConsumerStatefulWidget {
  const OzzieView({
    super.key,
    required this.mood,
    required this.level,
    this.size = 120,
    this.semanticLabel,
  });

  final OzzieMood mood;
  final int level;
  final double size;
  final String? semanticLabel;

  @override
  ConsumerState<OzzieView> createState() => _OzzieViewState();
}

class _OzzieViewState extends ConsumerState<OzzieView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((elapsed) {
    setState(() => _seconds = elapsed.inMicroseconds / 1e6);
  });
  double _seconds = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    final animate = ref.read(ambientMotionProvider) && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_ticker.isActive) {
      _ticker.start();
    } else if (!animate && _ticker.isActive) {
      _ticker.stop();
      _seconds = 0;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(ambientMotionProvider, (_, _) => _sync());
    return Semantics(
      image: true,
      label: widget.semanticLabel,
      child: SizedBox(
        width: widget.size,
        height: widget.size * 1.25,
        child: CustomPaint(
          painter: OzziePainter(mood: widget.mood, seconds: _seconds, level: widget.level),
        ),
      ),
    );
  }
}
