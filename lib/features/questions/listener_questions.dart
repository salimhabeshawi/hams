// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/ui/expressive_widgets.dart';
import '../../platform/engine.dart';
import 'compose_dialogs.dart';
import 'questions_controller.dart';
import 'questions_sheet.dart';

class ListenerQuestions extends StatefulWidget {
  const ListenerQuestions({
    required this.controller,
    required this.onAsked,
    super.key,
  });
  final QuestionsController controller;
  final VoidCallback onAsked;

  @override
  State<ListenerQuestions> createState() => _ListenerQuestionsState();
}

class _ListenerQuestionsState extends State<ListenerQuestions> {
  final _text = TextEditingController();
  bool _sending = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    setState(() => _sending = true);
    final problem = await widget.controller.run(
      (engine) => engine.askQuestion(_text.text),
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      _problem = problem;
      if (problem == null) _text.clear();
    });
    if (problem == null) widget.onAsked();
  }

  Future<void> _withdraw(ChatItem item) async {
    final problem = await widget.controller.run(
      (engine) => engine.withdrawQuestion(item.id ?? ''),
    );
    if (mounted) setState(() => _problem = problem);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final state = widget.controller.state;
      final items = state?.items ?? const <ChatItem>[];
      bool needsAnswer(ChatItem item) =>
          item.kind == 'poll' && item.state == 'open' && item.done != true;
      // Newest at the bottom, with a question that needs an answer last.
      final ordered = [
        ...items.where((item) => !needsAnswer(item)),
        ...items.where(needsAnswer),
      ];
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.l10n.questionsTitle,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ordered.isEmpty
                  ? SingleChildScrollView(
                      child: ExpressiveEmptyState(
                        title: context.l10n.askSpeakerTitle,
                        message: context.l10n.askSpeakerBody,
                        icon: Icons.forum_outlined,
                      ),
                    )
                  : ListView(
                      reverse: true,
                      children: [
                        for (final item in ordered.reversed)
                          _entry(context, item),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
            _input(context, state),
          ],
        ),
      );
    },
  );

  Widget _input(BuildContext context, ChatState? state) {
    final blocked = switch (state) {
      _ when widget.controller.reconnecting => context.l10n.problemOffline,
      ChatState(online: true, enabled: false) =>
        context.l10n.questionsOffForAll,
      ChatState(online: true, canAsk: false) =>
        context.l10n.questionsStoppedForYou,
      ChatState(online: true) => null,
      _ => context.l10n.questionsUnsupported,
    };
    if (blocked != null) {
      return Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(blocked, textAlign: TextAlign.center),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_problem != null) ProblemText(_problem!),
        const SizedBox(height: 8),
        CountedField(
          controller: _text,
          max: ChatLimits.question,
          label: context.l10n.yourQuestion,
          maxLines: 3,
          suffix: ListenableBuilder(
            listenable: _text,
            builder: (context, _) => IconButton(
              tooltip: context.l10n.send,
              icon: const Icon(Icons.send),
              onPressed:
                  !_sending && ChatLimits.fits(_text.text, ChatLimits.question)
                  ? _ask
                  : null,
            ),
          ),
        ),
        Text(
          context.l10n.speakerSeesName,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _entry(BuildContext context, ChatItem item) => switch (item.kind) {
    'message' => EntryCard(
      key: ValueKey(item.id),
      label: context.l10n.messageFromSpeaker,
      icon: Icons.campaign_outlined,
      text: item.text ?? '',
      color: Theme.of(context).colorScheme.tertiaryContainer,
      children: const [],
    ),
    'poll' => _PollCard(
      key: ValueKey(item.id),
      item: item,
      controller: widget.controller,
    ),
    _ => _question(context, item),
  };

  Widget _question(BuildContext context, ChatItem item) {
    final mine = item.mine == true;
    final failed = item.state == 'failed';
    final waiting = item.state == 'open' || item.state == 'sending';
    return EntryCard(
      key: ValueKey(item.id),
      label: mine ? context.l10n.yourQuestion : context.l10n.sharedByTheSpeaker,
      icon: mine ? Icons.help_outline : Icons.groups_outlined,
      text: item.text ?? '',
      color: mine ? Theme.of(context).colorScheme.secondaryContainer : null,
      children: [
        if (item.reply != null)
          ReplyText(label: context.l10n.speakersReply, text: item.reply!)
        else
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(switch (item.state) {
              'sending' => context.l10n.sending,
              'failed' => context.l10n.notSent,
              'answered' => context.l10n.answered,
              _ => context.l10n.waitingForReply,
            }),
          ),
        if (failed) ProblemText(item.problem ?? 'unavailable'),
        if (mine && item.shared == true)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              context.l10n.sharedWithoutName,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (waiting || failed)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => _withdraw(item),
              child: Text(
                failed ? context.l10n.dismiss : context.l10n.withdraw,
              ),
            ),
          ),
      ],
    );
  }
}

class _PollCard extends StatefulWidget {
  const _PollCard({required this.item, required this.controller, super.key});
  final ChatItem item;
  final QuestionsController controller;

  @override
  State<_PollCard> createState() => _PollCardState();
}

class _PollCardState extends State<_PollCard> {
  final _text = TextEditingController();
  int? _choice;
  bool _sending = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final typed = (widget.item.choices ?? const <String>[]).isEmpty;
    final problem = await widget.controller.run(
      (engine) => engine.answerPoll(
        widget.item.id ?? '',
        text: typed ? _text.text : null,
        choice: typed ? null : _choice,
      ),
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final choices = item.choices ?? const <String>[];
    final open = item.state == 'open' && item.done != true;
    final own = item.myText ?? choiceText(choices, item.myChoice);
    return EntryCard(
      label: context.l10n.speakerAsks,
      icon: Icons.how_to_vote_outlined,
      text: item.text ?? '',
      color: open ? Theme.of(context).colorScheme.primaryContainer : null,
      children: [
        if (open) ...[
          const SizedBox(height: 8),
          if (choices.isEmpty)
            CountedField(
              controller: _text,
              max: ChatLimits.question,
              label: context.l10n.yourAnswer,
            )
          else
            RadioGroup<int>(
              groupValue: _choice,
              onChanged: (value) => setState(() => _choice = value),
              child: Column(
                children: [
                  for (final (index, choice) in choices.indexed)
                    RadioListTile<int>(
                      contentPadding: EdgeInsets.zero,
                      value: index,
                      title: Text(choice),
                    ),
                ],
              ),
            ),
          if (_problem != null) ProblemText(_problem!),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: ListenableBuilder(
              listenable: _text,
              builder: (context, _) {
                final ready = choices.isEmpty
                    ? ChatLimits.fits(_text.text, ChatLimits.question)
                    : _choice != null;
                return FilledButton(
                  onPressed: ready && !_sending ? _send : null,
                  child: Text(context.l10n.sendAnswer),
                );
              },
            ),
          ),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              own != null
                  ? context.l10n.youAnswered(own)
                  : item.done == true
                  ? context.l10n.answerSent
                  : context.l10n.closedQuestion,
            ),
          ),
        if (item.totals != null)
          PollResults(choices: choices, totals: item.totals!),
        if (item.sharedAnswer != null)
          ReplyText(label: context.l10n.sharedAnswer, text: item.sharedAnswer!),
      ],
    );
  }
}
