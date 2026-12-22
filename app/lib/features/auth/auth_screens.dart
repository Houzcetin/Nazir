import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/auth_repository.dart';
import '../../data/providers.dart';

const healthDisclosure =
    'We read sleep, heart rate and activity from Google Health to show your '
    'daily summary, trends and coach insights. Only daily summaries are stored, '
    'never raw readings. This is for general wellness and is not medical advice. '
    'Your data can be exported and deleted.';

/// The first screen: a lane sweeps up a navy page and the runner sets off.
/// Always on the night theme, whatever the system setting.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) => Theme(
    data: buildTheme(Brightness.dark),
    child: Builder(builder: (context) {
      final theme = Theme.of(context);
      final mist = theme.colorScheme.onSurfaceVariant;
      return Scaffold(
        backgroundColor: AppColors.navy,
        body: LayoutBuilder(builder: (context, box) {
          // Scaled to the width on phones; capped on wide screens so the title
          // and button stay in view.
          final full = box.maxWidth * 460 / 390;
          final artHeight = box.maxWidth < 600 ? full : math.min(full, box.maxHeight * 0.5);
          return Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: artHeight,
                child: const ExcludeSemantics(child: _WelcomeLane()),
              ),
              SafeArea(
                child: SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight - 48),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(24, artHeight * 0.62, 24, 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('WEARABLE COMPANION', style: AppType.label(size: 14, color: AppColors.volt)),
                              const SizedBox(height: 10),
                              Semantics(
                                header: true,
                                child: Text('Know your usual.', style: AppType.number(76, color: Colors.white).copyWith(height: 0.88)),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'Your watch data, compared with your own normal. Not anyone else’s.',
                                style: theme.textTheme.bodyLarge?.copyWith(fontSize: 18, color: mist),
                              ),
                              const SizedBox(height: 24),
                              FilledButton(
                                onPressed: () => context.go('/sign-in'),
                                style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
                                child: const Text('Continue'),
                              ),
                              const SizedBox(height: 24),
                              Text('Your health data, your choice',
                                style: theme.textTheme.titleSmall?.copyWith(color: Colors.white)),
                              const SizedBox(height: 6),
                              Text(healthDisclosure,
                                style: theme.textTheme.bodySmall?.copyWith(color: mist, fontSize: 13, height: 1.45)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      );
    }),
  );
}

/// The welcome art: a lane drawn in from the bottom left, then a volt runner
/// sets off up it. Drawn complete at once with Reduce Motion.
class _WelcomeLane extends StatefulWidget {
  const _WelcomeLane();
  @override
  State<_WelcomeLane> createState() => _WelcomeLaneState();
}

class _WelcomeLaneState extends State<_WelcomeLane> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else if (_c.value == 0) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) => CustomPaint(painter: _WelcomeLanePainter(_c.value), size: Size.infinite),
  );
}

class _WelcomeLanePainter extends CustomPainter {
  _WelcomeLanePainter(this.t);
  final double t;

  // Drawn on a 390 × 460 board, scaled to the height and centred. When the
  // screen is wider than the board, a straight run-in [lead] board units long
  // reaches the left edge.
  static Path _curve(double y0, double c1x, double c2x, double c2y, double mx, double my,
          double c3x, double c3y, double c4x, double c4y, double ex, double lead) =>
      Path()
        ..moveTo(-20 - lead, y0)
        ..lineTo(-20, y0)
        ..cubicTo(c1x, y0, c2x, c2y, mx, my)
        ..cubicTo(c3x, c3y, c4x, c4y, ex, -160);

  static Path _centre(double lead) => _curve(440, 120, 200, 340, 210, 240, 220, 140, 290, -20, 330, lead);
  static Path _inner(double lead) => _curve(392, 110, 165, 320, 172, 230, 179, 140, 250, -60, 282, lead);
  static Path _outer(double lead) => _curve(488, 130, 235, 360, 248, 250, 261, 140, 330, 20, 378, lead);

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.height / 460;
    final lead = math.max(0.0, (size.width / k - 390) / 2);
    canvas.scale(k);
    canvas.translate(lead, 0);
    final centre = _centre(lead);
    final draw = Curves.easeOutCubic.transform((t / 0.6).clamp(0.0, 1.0));
    final run = const Cubic(0.22, 0.9, 0.28, 1).transform(((t - 0.12) / 0.88).clamp(0.0, 1.0));
    void partial(Path path, Paint paint, double f) {
      for (final m in path.computeMetrics()) {
        canvas.drawPath(m.extractPath(0, m.length * f), paint);
      }
    }
    partial(centre, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 96
      ..color = AppColors.sleep, draw);
    final chalk = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = Colors.white.withValues(alpha: 0.6);
    partial(_inner(lead), chalk, draw);
    partial(_outer(lead), chalk, (draw - 0.05).clamp(0.0, 1.0));
    // The runner, along the middle of the lane.
    final metric = centre.computeMetrics().first;
    final stop = lead + (metric.length - lead) * 0.62;
    final tangent = metric.getTangentForOffset(stop * run);
    if (tangent != null && t > 0.12) {
      canvas.drawCircle(tangent.position, 16, Paint()..color = AppColors.ink);
      canvas.drawCircle(tangent.position, 13, Paint()..color = AppColors.volt);
    }
  }

  @override
  bool shouldRepaint(_WelcomeLanePainter old) => old.t != t;
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});
  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).signInWithGoogle();
      if (mounted) context.go('/consent');
    } catch (error) {
      if (mounted) {
        setState(
          () =>
              _error = _message(error, 'Could not sign in. Please try again.'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _AuthPage(
    title: 'Sign in',
    icon: Icons.person_outline,
    children: [
      const Text(
        'Use your Google account. This step only shares your basic identity, '
        'such as your name and email. You choose whether to connect health data next.',
      ),
      const SizedBox(height: 24),
      if (_error != null) _ErrorText(_error!),
      if (_busy) const _Progress('Signing in…'),
      FilledButton.icon(
        onPressed: _busy ? null : _signIn,
        icon: const Icon(Icons.login),
        label: const Text('Sign in with Google'),
      ),
      TextButton(
        onPressed: _busy ? null : () => context.go('/welcome'),
        child: const Text('Read the disclosure'),
      ),
    ],
  );
}

class ConsentScreen extends ConsumerStatefulWidget {
  const ConsentScreen({super.key});
  @override
  ConsumerState<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends ConsumerState<ConsentScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _agree() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(profileRepositoryProvider).grantHealthConsent(user.id);
      // Read the trigger-owned timestamp back; never set consent locally.
      ref.invalidate(profileProvider);
      final profile = await ref.read(profileProvider.future);
      if (profile?.hasHealthConsent != true) {
        throw const UserFacingException(
          'Consent has not been saved yet. Please try again.',
        );
      }
      if (mounted) context.go('/connect');
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = _message(
            error,
            'Could not save your consent. Please try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    return _AuthPage(
      title: 'Your health-data consent',
      icon: Icons.privacy_tip_outlined,
      children: [
        const Text(healthDisclosure),
        const SizedBox(height: 16),
        const Text(
          'By choosing “I agree”, you allow us to process these daily health '
          'summaries. Connecting Google Health is a separate step. '
          'You can choose “Not now” and use the app without connecting.',
        ),
        const SizedBox(height: 24),
        if (profile.isLoading) const _Progress('Loading your account…'),
        if (profile.hasError) ...[
          const _ErrorText(
            'Could not load your account or update its timezone. Please try again.',
          ),
          OutlinedButton(
            onPressed: () => ref.invalidate(profileProvider),
            child: const Text('Retry'),
          ),
        ],
        if (_error != null) _ErrorText(_error!),
        if (_busy) const _Progress('Saving your consent…'),
        FilledButton(
          onPressed: _busy || !profile.hasValue || profile.hasError
              ? null
              : _agree,
          child: const Text('I agree'),
        ),
        TextButton(
          onPressed: _busy || !profile.hasValue || profile.hasError
              ? null
              : () {
                  ref.read(consentDeferredProvider.notifier).defer();
                  ref.read(connectionDeferredProvider.notifier).defer();
                  context.go('/today');
                },
          child: const Text('Not now'),
        ),
      ],
    );
  }
}

class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({super.key});
  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  bool _busy = false;
  String? _error;
  String _progress = 'Opening Google Health…';

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
      _progress = 'Opening Google Health…';
    });
    try {
      await ref.read(healthRepositoryProvider).connect();
      if (!mounted) return;
      setState(() => _progress = 'Checking your connection…');
      // The server owns status; a browser callback alone is not enough.
      ref.invalidate(connectionProvider);
      final connection = await ref.read(connectionProvider.future);
      if (connection?.isActive != true) {
        throw const UserFacingException(
          'Your connection is not active yet. Please try again.',
        );
      }
      ref.invalidate(todayDataProvider);
      if (mounted) context.go('/today');
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = _message(
            error,
            'Could not connect Google Health. Please try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final connection = ref.watch(connectionProvider);
    final connected = connection.value?.isActive == true;
    return _AuthPage(
      title: connected ? 'Google Health is connected' : 'Connect Google Health',
      icon: Icons.watch_outlined,
      children: [
        if (connected)
          const Text(
            'Reconnect to give the app access it is missing, such as your watch’s '
            'battery. Google will ask you to approve access in a secure browser window.',
          )
        else ...[
          const Text(
            'Allow read access to your sleep, heart rate and activity. '
            'Google will ask you to approve access in a secure browser window.',
          ),
          const SizedBox(height: 12),
          const Text(
            'After connecting, use “Sync now” on Today to fetch your first daily summary.',
          ),
        ],
        const SizedBox(height: 24),
        if (connection.isLoading && !_busy)
          const _Progress('Checking your connection…'),
        if (connection.hasError) ...[
          const _ErrorText('Could not check your connection.'),
          OutlinedButton(
            onPressed: () => ref.invalidate(connectionProvider),
            child: const Text('Retry status'),
          ),
        ],
        if (_error != null) _ErrorText(_error!),
        if (_busy) _Progress(_progress),
        FilledButton.icon(
          onPressed: _busy ? null : _connect,
          icon: const Icon(Icons.link),
          label: Text(
            _error != null
                ? 'Try again'
                : connected
                ? 'Reconnect Google Health'
                : 'Connect Google Health',
          ),
        ),
        if (connected)
          TextButton(
            onPressed: _busy ? null : () => context.go('/settings'),
            child: const Text('Back'),
          )
        else
          TextButton(
            onPressed: _busy
                ? null
                : () {
                    ref.read(connectionDeferredProvider.notifier).defer();
                    context.go('/today');
                  },
            child: const Text('Skip for now'),
          ),
      ],
    );
  }
}

String _message(Object error, String fallback) =>
    error is UserFacingException ? error.message : fallback;

class _AuthPage extends StatelessWidget {
  const _AuthPage({
    required this.title,
    required this.icon,
    required this.children,
  });
  final String title;
  final IconData icon;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(
                    icon,
                    size: 40,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 24),
                Semantics(
                  header: true,
                  child: Text(title, style: AppType.number(44, color: Theme.of(context).colorScheme.onSurface)),
                ),
                const SizedBox(height: 16),
                ...children,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Progress extends StatelessWidget {
  const _Progress(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      children: [
        const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(label)),
      ],
    ),
  );
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );
}
