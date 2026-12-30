// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/ui/expressive_widgets.dart';
import 'questions_controller.dart';

String problemMessage(BuildContext context, String problem) =>
    switch (problem) {
      'too_long' => context.l10n.problemTooLong,
      'off' => context.l10n.questionsOffForAll,
      'stopped' => context.l10n.questionsStoppedForYou,
      'too_many' => context.l10n.problemTooMany,
      'too_fast' => context.l10n.problemTooFast,
      'offline' => context.l10n.problemOffline,
      'gone' => context.l10n.problemGone,
      'choices' => context.l10n.problemChoices,
      'already_open' => context.l10n.problemAlreadyOpen,
      _ => context.l10n.problemUnavailable,
    };

/// A text field that counts what the engine counts.
class CountedField extends StatelessWidget {
  const CountedField({
    required this.controller,
    required this.max,
    required this.label,
    this.autofocus = false,
    this.maxLines = 4,
    this.suffix,
    super.key,
  });

  final TextEditingController controller;
  final int max;
  final String label;
  final bool autofocus;
  final int maxLines;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final count = ChatLimits.count(value.text);
          return TextField(
            controller: controller,
            autofocus: autofocus,
            minLines: 1,
            maxLines: maxLines,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: label,
              counterText: '$count / $max',
              errorText: count > max ? context.l10n.problemTooLong : null,
              suffixIcon: suffix,
            ),
          );
        },
      );
}

/// Asks for one text. It stays open, with the text kept, until sending works.
class ComposeDialog extends StatefulWidget {
  const ComposeDialog({
    required this.title,
    required this.label,
    required this.max,
    required this.onSend,
    this.quote,
    super.key,
  });

  final String title;
  final String label;
  final int max;
  final String? quote;
  final Future<String?> Function(String text) onSend;

  @override
  State<ComposeDialog> createState() => _ComposeDialogState();
}

class _ComposeDialogState extends State<ComposeDialog> {
  final _text = TextEditingController();
  bool _sending = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final problem = await widget.onSend(_text.text);
    if (!mounted) return;
    if (problem == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _sending = false;
        _problem = problem;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.quote != null) ...[
          Text(widget.quote!, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 16),
        ],
        CountedField(
          controller: _text,
          max: widget.max,
          label: widget.label,
          autofocus: true,
        ),
        if (_problem != null) ProblemText(_problem!),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.cancel),
      ),
      ListenableBuilder(
        listenable: _text,
        builder: (context, _) => FilledButton(
          onPressed: !_sending && ChatLimits.fits(_text.text, widget.max)
              ? _send
              : null,
          child: Text(context.l10n.send),
        ),
      ),
    ],
  );
}

class ProblemText extends StatelessWidget {
  const ProblemText(this.problem, {super.key});
  final String problem;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Semantics(
      liveRegion: true,
      child: Text(
        problemMessage(context, problem),
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );
}

/// Asks everyone a question, with typed answers or choices to tap.
class AskEveryoneDialog extends StatefulWidget {
  const AskEveryoneDialog({required this.onSend, super.key});
  final Future<String?> Function(String text, List<String> choices) onSend;

  @override
  State<AskEveryoneDialog> createState() => _AskEveryoneDialogState();
}

class _AskEveryoneDialogState extends State<AskEveryoneDialog> {
  final _text = TextEditingController();
  final _choices = [TextEditingController(), TextEditingController()];
  bool _withChoices = false;
  bool _sending = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    for (final choice in _choices) {
      choice.dispose();
    }
    super.dispose();
  }

  bool get _valid {
    if (!ChatLimits.fits(_text.text, ChatLimits.question)) return false;
    if (!_withChoices) return true;
    final values = _choices.map((choice) => choice.text.trim()).toSet();
    return values.length == _choices.length &&
        values.every((value) => ChatLimits.fits(value, ChatLimits.choice));
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final problem = await widget.onSend(_text.text, [
      if (_withChoices)
        for (final choice in _choices) choice.text,
    ]);
    if (!mounted) return;
    if (problem == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _sending = false;
        _problem = problem;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(context.l10n.askEveryone),
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CountedField(
            controller: _text,
            max: ChatLimits.question,
            label: context.l10n.yourQuestion,
            autofocus: true,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              ConnectedChoice<bool>(
                value: false,
                groupValue: _withChoices,
                label: context.l10n.typedAnswers,
                onChanged: (value) => setState(() => _withChoices = value),
              ),
              const SizedBox(width: 8),
              ConnectedChoice<bool>(
                value: true,
                groupValue: _withChoices,
                label: context.l10n.choices,
                onChanged: (value) => setState(() => _withChoices = value),
              ),
            ],
          ),
          if (_withChoices) ...[
            for (final (index, choice) in _choices.indexed)
              Padding(
                key: ObjectKey(choice),
                padding: const EdgeInsets.only(top: 12),
                child: CountedField(
                  controller: choice,
                  max: ChatLimits.choice,
                  label: context.l10n.choiceNumber('${index + 1}'),
                  maxLines: 2,
                  suffix: _choices.length <= ChatLimits.minChoices
                      ? null
                      : IconButton(
                          tooltip: context.l10n.removeChoice,
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            setState(() => _choices.remove(choice));
                            // Its field is still mounted until the next frame.
                            WidgetsBinding.instance.addPostFrameCallback(
                              (_) => choice.dispose(),
                            );
                          },
                        ),
                ),
              ),
            if (_choices.length < ChatLimits.maxChoices)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () =>
                      setState(() => _choices.add(TextEditingController())),
                  icon: const Icon(Icons.add),
                  label: Text(context.l10n.addChoice),
                ),
              ),
          ],
          if (_problem != null) ProblemText(_problem!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.cancel),
      ),
      ListenableBuilder(
        listenable: Listenable.merge([_text, ..._choices]),
        builder: (context, _) => FilledButton(
          onPressed: !_sending && _valid ? _send : null,
          child: Text(context.l10n.send),
        ),
      ),
    ],
  );
}
