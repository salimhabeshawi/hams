// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/ui/expressive_widgets.dart';
import '../../platform/engine.dart';
import 'compose_dialogs.dart';
import 'questions_controller.dart';
import 'questions_sheet.dart';

enum _AskerAction { toggleQuestions, block }

class SpeakerQuestions extends StatelessWidget {
  const SpeakerQuestions({
    required this.controller,
    required this.onBlock,
    super.key,
  });
  final QuestionsController controller;
  final Future<void> Function(String deviceId) onBlock;

  Future<void> _do(Future<void> Function(Engine engine) action) =>
      controller.run((engine) async {
        await action(engine);
        return null;
      });

  void _compose(BuildContext context, Widget dialog) =>
      showDialog<void>(context: context, builder: (_) => dialog);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final items = controller.state?.items ?? const <ChatItem>[];
      final waiting = items.where((item) => item.state == 'open').toList()
        // The question to everyone stays on top while it is open.
        ..sort(
          (a, b) => (a.kind == 'poll' ? 0 : 1) - (b.kind == 'poll' ? 0 : 1),
        );
      final earlier = items.reversed.where((item) => item.state != 'open');
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Text(
            context.l10n.questionsTitle,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.l10n.allowQuestions),
            value: controller.state?.enabled ?? true,
            onChanged: (value) =>
                _do((engine) => engine.setQuestionsEnabled(value)),
          ),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => _compose(
                  context,
                  ComposeDialog(
                    title: context.l10n.messageEveryone,
                    label: context.l10n.yourMessage,
                    max: ChatLimits.reply,
                    onSend: (text) =>
                        controller.run((e) => e.messageEveryone(text)),
                  ),
                ),
                icon: const Icon(Icons.campaign_outlined),
                label: Text(context.l10n.messageEveryone),
              ),
              FilledButton.tonalIcon(
                onPressed: () => _compose(
                  context,
                  AskEveryoneDialog(
                    onSend: (text, choices) =>
                        controller.run((e) => e.askEveryone(text, choices)),
                  ),
                ),
                icon: const Icon(Icons.how_to_vote_outlined),
                label: Text(context.l10n.askEveryone),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (items.isEmpty)
            ExpressiveEmptyState(
              title: context.l10n.noQuestionsTitle,
              message: context.l10n.noQuestionsBody,
              icon: Icons.forum_outlined,
            ),
          for (final item in waiting) _entry(context, item),
          if (waiting.isNotEmpty && earlier.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                context.l10n.earlier,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          for (final item in earlier) _entry(context, item),
        ],
      );
    },
  );

  Widget _entry(BuildContext context, ChatItem item) => switch (item.kind) {
    'message' => EntryCard(
      key: ValueKey(item.id),
      label: context.l10n.sentToEveryone,
      icon: Icons.campaign_outlined,
      text: item.text ?? '',
      children: const [],
    ),
    'poll' => _poll(context, item),
    _ => _question(context, item),
  };

  Widget _question(BuildContext context, ChatItem item) {
    final id = item.id ?? '';
    final open = item.state == 'open';
    return EntryCard(
      key: ValueKey(id),
      label: item.name ?? context.l10n.listenerFallbackName,
      icon: open ? Icons.help_outline : Icons.check_circle_outline,
      text: item.text ?? '',
      color: open ? Theme.of(context).colorScheme.secondaryContainer : null,
      trailing: PopupMenuButton<_AskerAction>(
        tooltip: context.l10n.listenerOptions,
        onSelected: (action) => switch (action) {
          _AskerAction.toggleQuestions => _do(
            (engine) => engine.setQuestionsStopped(
              item.deviceId ?? '',
              item.stopped != true,
            ),
          ),
          _AskerAction.block => _do((_) => onBlock(item.deviceId ?? '')),
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: _AskerAction.toggleQuestions,
            child: Text(
              item.stopped == true
                  ? context.l10n.allowTheirQuestions
                  : context.l10n.stopTheirQuestions,
            ),
          ),
          PopupMenuItem(
            value: _AskerAction.block,
            child: Text(context.l10n.blockListener),
          ),
        ],
      ),
      children: [
        if (item.reply != null) ...[
          ReplyText(label: context.l10n.yourReply, text: item.reply!),
          _shareSwitch(
            context.l10n.shareWithEveryone,
            item.shared == true,
            (value) => _do((engine) => engine.shareItem(id, shared: value)),
          ),
        ] else if (!open)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(context.l10n.answered),
          ),
        if (open)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => _do((engine) => engine.markAnswered(id)),
                  child: Text(context.l10n.markAnswered),
                ),
                FilledButton(
                  onPressed: () => _compose(
                    context,
                    ComposeDialog(
                      title: context.l10n.reply,
                      label: context.l10n.yourReply,
                      quote: item.text,
                      max: ChatLimits.reply,
                      onSend: (text) =>
                          controller.run((e) => e.replyToQuestion(id, text)),
                    ),
                  ),
                  child: Text(context.l10n.reply),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _shareSwitch(String label, bool value, ValueChanged<bool> onChanged) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        value: value,
        onChanged: onChanged,
      );

  Widget _poll(BuildContext context, ChatItem item) {
    final id = item.id ?? '';
    final open = item.state == 'open';
    final choices = item.choices ?? const <String>[];
    final answers = item.answers ?? const <ChatAnswer>[];
    return EntryCard(
      key: ValueKey(id),
      label: open ? context.l10n.askedEveryone : context.l10n.closedQuestion,
      icon: Icons.how_to_vote_outlined,
      text: item.text ?? '',
      color: open ? Theme.of(context).colorScheme.primaryContainer : null,
      children: [
        const SizedBox(height: 8),
        Text(context.l10n.answerCount(answers.length)),
        if (choices.isNotEmpty) ...[
          PollResults(choices: choices, totals: item.totals ?? const <int>[]),
          _shareSwitch(
            context.l10n.shareTotals,
            item.shared == true,
            (value) => _do((engine) => engine.shareItem(id, shared: value)),
          ),
        ],
        if (answers.isNotEmpty)
          ExpansionTile(
            key: PageStorageKey('answers-$id'),
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            initiallyExpanded: choices.isEmpty,
            title: Text(context.l10n.answers),
            children: [
              for (final answer in answers)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    answer.text ?? choiceText(choices, answer.choice) ?? '',
                  ),
                  subtitle: Text(
                    answer.name ?? context.l10n.listenerFallbackName,
                  ),
                  trailing: choices.isNotEmpty
                      ? null
                      : FilterChip(
                          label: Text(context.l10n.share),
                          tooltip: context.l10n.shareWithEveryone,
                          selected: answer.shared == true,
                          onSelected: (value) => _do(
                            (engine) => engine.shareItem(
                              id,
                              answerId: answer.id,
                              shared: value,
                            ),
                          ),
                        ),
                ),
            ],
          ),
        if (open)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => _do((engine) => engine.closePoll(id)),
              child: Text(context.l10n.stopAnswers),
            ),
          ),
      ],
    );
  }
}
