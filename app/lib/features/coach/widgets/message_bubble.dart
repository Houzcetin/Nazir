import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../core/widgets/connect_prompt.dart';
import '../../../data/coach_repository.dart';
import 'answer_visual.dart';
import 'numbers_used.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    this.question = '',
    this.onFollowUp,
  });
  final CoachMessage message;

  /// The question this answer replies to; helps pick what to chart.
  final String question;

  /// Fills the input with a follow-up question (answers only).
  final ValueChanged<String>? onFollowUp;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final user = message.isUser;
    // Your messages: ink by day, volt at night. The coach answers on a card.
    final userBg = dark ? AppColors.volt : AppColors.ink;
    final userFg = dark ? AppColors.ink : Colors.white;
    const r = Radius.circular(AppRadius.card);
    const tail = Radius.circular(6);
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: user ? 360 : 460,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: EdgeInsets.fromLTRB(16, user ? 12 : 14, 16, user ? 12 : 14),
          decoration: BoxDecoration(
            color: user ? userBg : scheme.surfaceContainerLowest,
            border: user ? null : Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.only(
              topLeft: r, topRight: r,
              bottomLeft: user ? r : tail,
              bottomRight: user ? tail : r,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!user) ...[
                const CoachTag(),
                const SizedBox(height: AppSpace.s),
              ],
              Semantics(
                label: user ? 'You' : 'Coach',
                child: Text(
                  message.content,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    fontSize: 16, fontWeight: user ? FontWeight.w500 : FontWeight.w400, height: 1.45,
                    color: user ? userFg : scheme.onSurface,
                  ),
                ),
              ),
              if (!user) ...[
                if (message.isDemo) ...[
                  const SizedBox(height: AppSpace.s),
                  const DemoDataChip(),
                ],
                AnswerVisual(
                  facts: message.facts,
                  answer: message.content,
                  question: question,
                  onFollowUp: onFollowUp,
                ),
                const SizedBox(height: AppSpace.m),
                NumbersUsed(facts: message.facts),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The small volt "COACH" tag on the coach's answers and tips.
class CoachTag extends StatelessWidget {
  const CoachTag({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: AppColors.volt, borderRadius: BorderRadius.circular(4)),
      child: Text('COACH', style: AppType.label(size: 11, color: AppColors.ink)),
    ),
  );
}
