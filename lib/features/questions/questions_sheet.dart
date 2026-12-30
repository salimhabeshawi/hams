// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import 'listener_questions.dart';
import 'questions_controller.dart';
import 'speaker_questions.dart';

/// Opens the button's sheet. Completes when it closes.
Future<void> showQuestions(
  BuildContext context,
  QuestionsController controller, {
  required bool speaker,
  Future<void> Function(String deviceId)? onBlock,
  VoidCallback? onAsked,
}) async {
  await controller.setOpen(true);
  if (!context.mounted) return controller.setOpen(false);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _QuestionsSheet(
      controller: controller,
      child: speaker
          ? SpeakerQuestions(controller: controller, onBlock: onBlock!)
          : ListenerQuestions(controller: controller, onAsked: onAsked!),
    ),
  );
  await controller.setOpen(false);
}

class QuestionsButton extends StatelessWidget {
  const QuestionsButton({
    required this.controller,
    required this.onPressed,
    super.key,
  });
  final QuestionsController controller;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => Badge.count(
      count: controller.unread,
      isLabelVisible: controller.unread > 0,
      child: FloatingActionButton.extended(
        onPressed: onPressed,
        tooltip: controller.unread > 0
            ? context.l10n.unreadCount(controller.unread)
            : null,
        icon: const Icon(Icons.forum_outlined),
        label: Text(context.l10n.questionsTitle),
      ),
    ),
  );
}

class _QuestionsSheet extends StatefulWidget {
  const _QuestionsSheet({required this.controller, required this.child});
  final QuestionsController controller;
  final Widget child;

  @override
  State<_QuestionsSheet> createState() => _QuestionsSheetState();
}

class _QuestionsSheetState extends State<_QuestionsSheet> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_closeWhenOver);
    unawaited(widget.controller.refresh());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_closeWhenOver);
    super.dispose();
  }

  /// The session ended: close the sheet and any dialog above it.
  void _closeWhenOver() {
    if (widget.controller.state != null || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    widget.controller.removeListener(_closeWhenOver);
    Navigator.of(context)
      ..popUntil((other) => identical(other, route))
      ..pop();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: FractionallySizedBox(heightFactor: .92, child: widget.child),
  );
}

/// Results of a question with choices, or the shared typed answer.
class PollResults extends StatelessWidget {
  const PollResults({required this.choices, required this.totals, super.key});
  final List<String> choices;
  final List<int> totals;

  @override
  Widget build(BuildContext context) {
    final all = totals.fold(0, (sum, value) => sum + value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, choice) in choices.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(choice)),
                      const SizedBox(width: 12),
                      Text('${totals.elementAtOrNull(index) ?? 0}'),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ExcludeSemantics(
                    child: LinearProgressIndicator(
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8),
                      value: all == 0
                          ? 0
                          : (totals.elementAtOrNull(index) ?? 0) / all,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A coloured card with a small label above its text.
class EntryCard extends StatelessWidget {
  const EntryCard({
    required this.label,
    required this.icon,
    required this.text,
    required this.children,
    this.color,
    this.trailing,
    super.key,
  });
  final String label;
  final IconData icon;
  final String text;
  final Color? color;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    color: color,
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 8),
          Text(text, style: Theme.of(context).textTheme.titleMedium),
          ...children,
        ],
      ),
    ),
  );
}

/// The speaker's reply under a question.
class ReplyText extends StatelessWidget {
  const ReplyText({required this.label, required this.text, super.key});
  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.subdirectory_arrow_right, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelMedium),
              Text(text),
            ],
          ),
        ),
      ],
    ),
  );
}
