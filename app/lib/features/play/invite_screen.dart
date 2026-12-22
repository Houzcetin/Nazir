import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme.dart';
import '../../core/widgets/app_card.dart';
import '../../data/friends_repository.dart';
import '../../data/providers.dart';
import 'domain/friends.dart';

/// The text sent with an invite.
String inviteMessage(FriendInvite invite) =>
    'Join me on Nazir and let\'s close our rings together. '
    'Open Play, tap "I have a code" and enter ${invite.display}. '
    'It works once, for 7 days.';

/// Invite a friend, join with a code, and choose what friends see.
class InviteScreen extends ConsumerStatefulWidget {
  const InviteScreen({super.key});

  @override
  ConsumerState<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends ConsumerState<InviteScreen> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  bool _nameLoaded = false;
  bool _joining = false, _savingName = false, _savingSharing = false;
  InviteResult? _result;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  String? get _userId => ref.read(currentUserProvider)?.id;

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _share(FriendInvite invite, BuildContext originContext) async {
    final box = originContext.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    try {
      await ref.read(exportShareProvider)(
        ShareParams(text: inviteMessage(invite), sharePositionOrigin: origin),
      );
    } catch (_) {
      if (mounted) _snack('Could not open sharing. Copy the code instead.');
    }
  }

  Future<void> _copy(FriendInvite invite) async {
    await Clipboard.setData(ClipboardData(text: invite.display));
    if (mounted) _snack('Code copied');
  }

  Future<void> _join() async {
    final code = normalizeInviteCode(_code.text);
    if (code.isEmpty || _joining) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _joining = true;
      _result = null;
      _error = null;
    });
    try {
      final result = await ref.read(friendsRepositoryProvider).acceptInvite(code);
      if (!mounted) return;
      setState(() => _result = result);
      if (result.joined) {
        _code.clear();
        ref.invalidate(friendBoardProvider);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not check the code. Please try again.');
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Future<void> _setSharing(bool on) async {
    final userId = _userId;
    if (userId == null || _savingSharing) return;
    setState(() => _savingSharing = true);
    try {
      await ref.read(friendsRepositoryProvider).setSharing(userId, on);
      ref.invalidate(friendBoardProvider);
      await ref.read(friendBoardProvider.future);
    } catch (_) {
      if (mounted) _snack('Could not change sharing. Please try again.');
    } finally {
      if (mounted) setState(() => _savingSharing = false);
    }
  }

  Future<void> _saveName() async {
    final userId = _userId;
    final name = _name.text.trim();
    if (userId == null || name.isEmpty || _savingName) return;
    FocusScope.of(context).unfocus();
    setState(() => _savingName = true);
    try {
      await ref.read(friendsRepositoryProvider).setDisplayName(userId, name);
      ref.invalidate(friendBoardProvider);
      if (mounted) _snack('Name saved');
    } catch (_) {
      if (mounted) _snack('Could not save your name. Please try again.');
    } finally {
      if (mounted) setState(() => _savingName = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final invite = ref.watch(friendInviteProvider);
    final board = ref.watch(friendBoardProvider).value;
    final me = board?.me;
    if (!_nameLoaded && me != null) {
      _name.text = me.displayName ?? '';
      _nameLoaded = true;
    }
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return Scaffold(
      appBar: AppBar(title: const Text('Invite a friend')),
      body: ListView(
        padding: AppSpace.page,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Play with a friend', style: AppType.number(28, color: theme.colorScheme.onSurface)),
                        const SizedBox(height: AppSpace.xs),
                        Text(
                          'Send this code. When your friend enters it, you join each other\'s '
                          'weekly league and can high-five each other.',
                          style: muted,
                        ),
                        const SizedBox(height: AppSpace.l),
                        invite.when(
                          loading: () => const LinearProgressIndicator(minHeight: 2),
                          error: (_, _) => Row(
                            children: [
                              const Expanded(child: Text('Could not create an invite.')),
                              TextButton(
                                onPressed: () => ref.invalidate(friendInviteProvider),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                          data: (invite) => _InviteCode(
                            invite: invite,
                            onShare: (origin) => _share(invite, origin),
                            onCopy: () => _copy(invite),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpace.m),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('I have a code', style: AppType.number(28, color: theme.colorScheme.onSurface)),
                        const SizedBox(height: AppSpace.m),
                        TextField(
                          controller: _code,
                          textCapitalization: TextCapitalization.characters,
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _join(),
                          inputFormatters: [LengthLimitingTextInputFormatter(40)],
                          decoration: const InputDecoration(
                            labelText: 'Invite code',
                            hintText: 'XXXX-XXXX',
                          ),
                        ),
                        const SizedBox(height: AppSpace.m),
                        FilledButton(
                          onPressed: _joining ? null : _join,
                          child: Text(_joining ? 'Checking…' : 'Join'),
                        ),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250),
                          child: _result == null && _error == null
                              ? const SizedBox.shrink()
                              : Padding(
                                  key: ValueKey(_result?.status ?? _error),
                                  padding: const EdgeInsets.only(top: AppSpace.m),
                                  child: Row(
                                    children: [
                                      Text(_result?.joined == true ? '🎉' : '⚠️'),
                                      const SizedBox(width: AppSpace.s),
                                      Expanded(
                                        child: Text(
                                          _error ?? _result!.message,
                                          style: theme.textTheme.bodyMedium,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpace.m),
                  AppCard(
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.s),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SwitchListTile(
                          title: const Text('Show me on friends\' boards'),
                          subtitle: const Text(
                            'Shares your points, rings, streak and level with friends only, '
                            'and lets you see theirs. Your health numbers stay private. '
                            'Turn it off any time.',
                          ),
                          value: board?.sharing ?? false,
                          onChanged: board == null || _savingSharing ? null : _setSharing,
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpace.l, AppSpace.s, AppSpace.l, AppSpace.s,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _name,
                                  maxLength: 40,
                                  textCapitalization: TextCapitalization.words,
                                  onSubmitted: (_) => _saveName(),
                                  decoration: const InputDecoration(
                                    labelText: 'Your name on boards',
                                    helperText: 'Friends see this name.',
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpace.s),
                              Padding(
                                padding: const EdgeInsets.only(top: AppSpace.s),
                                child: TextButton(
                                  onPressed: board == null || _savingName ? null : _saveName,
                                  child: const Text('Save'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InviteCode extends StatelessWidget {
  const _InviteCode({required this.invite, required this.onShare, required this.onCopy});
  final FriendInvite invite;
  final void Function(BuildContext origin) onShare;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = invite.daysLeft(DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.l),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(AppRadius.inset),
          ),
          child: Column(
            children: [
              Text('Invite code', style: theme.textTheme.labelMedium),
              const SizedBox(height: AppSpace.xs),
              SelectableText(
                invite.display,
                semanticsLabel: 'Invite code ${invite.display.split('').join(' ')}',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: AppSpace.xs),
              Text(
                'Works once · expires in ${days == 1 ? '1 day' : '$days days'}',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.m),
        Row(
          children: [
            Expanded(
              child: Builder(
                builder: (buttonContext) => FilledButton.icon(
                  onPressed: () => onShare(buttonContext),
                  icon: const Icon(Icons.ios_share),
                  label: const Text('Share invite'),
                ),
              ),
            ),
            const SizedBox(width: AppSpace.s),
            OutlinedButton.icon(
              onPressed: onCopy,
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copy'),
            ),
          ],
        ),
      ],
    );
  }
}
