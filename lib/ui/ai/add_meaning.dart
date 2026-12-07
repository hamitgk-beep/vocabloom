import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_state.dart';
import '../../l10n.dart';
import '../../online/meaning_suggestion.dart';

/// The Turkish meanings of an AI word answer: the text after its
/// "**Türkçesi:**" (word panel) or "**Bu cümlede:**" (meaning in a sentence)
/// heading, on the same line or the next one, without Markdown. Null when
/// the answer has no such part.
String? aiTurkishMeaning(String answer) {
  final lines = answer.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final m = RegExp(r'^\s*[-*]*\s*\**\s*(?:Türkçesi|Bu cümlede)\s*:?\s*\**\s*:?\s*(.*)$', caseSensitive: false).firstMatch(lines[i]);
    if (m == null) continue;
    var rest = m.group(m.groupCount)!;
    if (rest.trim().isEmpty && i + 1 < lines.length) rest = lines[i + 1];
    rest = rest.replaceAll('*', '').replaceFirst(RegExp(r'^\s*[-•]\s*'), '').trim();
    if (rest.endsWith('.')) rest = rest.substring(0, rest.length - 1).trim();
    if (rest.isEmpty) return null;
    return rest.length > 80 ? rest.substring(0, 80).trim() : rest;
  }
  return null;
}

/// "Sözlüğüme ekle" under an AI word answer: the learner checks (and may
/// edit) the Turkish, which is then kept in their own dictionary on this
/// device. They may also suggest it for the shared dictionary, which opens a
/// ready-filled GitHub issue they see before sending.
class AddMeaningButton extends StatelessWidget {
  final AppState app;
  final String lemma;
  final String answer;

  /// The dictionary's English definition, if any (goes with a suggestion).
  final String? en;
  final VoidCallback onSaved;
  const AddMeaningButton({super.key, required this.app, required this.lemma, required this.answer, this.en, required this.onSaved});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.tonalIcon(
          key: const ValueKey('add-meaning'),
          onPressed: () => _open(context),
          icon: const Icon(Icons.bookmark_add_outlined, size: 18),
          label: Text(L('Sözlüğüme ekle', 'Add to my dictionary')),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final proposed = aiTurkishMeaning(answer) ?? '';
    final res = await showDialog<(String, bool)>(context: context, builder: (_) => _AddMeaningDialog(lemma: lemma, initial: proposed));
    if (res == null) return;
    final (tr, suggest) = res;
    app.user.saveUserMeaning(lemma, tr, en: en, source: 'ai');
    onSaved();
    if (!suggest) return;
    final ok = await launchUrl(meaningSuggestionUrl(word: lemma, tr: tr, en: en, fromAi: true), mode: LaunchMode.externalApplication);
    if (ok) app.user.markUserMeaningReported(lemma);
  }
}

class _AddMeaningDialog extends StatefulWidget {
  final String lemma;
  final String initial;
  const _AddMeaningDialog({required this.lemma, required this.initial});

  @override
  State<_AddMeaningDialog> createState() => _AddMeaningDialogState();
}

class _AddMeaningDialogState extends State<_AddMeaningDialog> {
  late final TextEditingController c = TextEditingController(text: widget.initial);
  bool suggest = false;

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return AlertDialog(
      title: Text(L('"${widget.lemma}" sözlüğüne ekle', 'Add "${widget.lemma}" to your dictionary')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(L('Yapay zekânın önerdiği Türkçe. Gerekirse düzelt; yalnızca senin cihazında saklanır.',
              'The Turkish the AI suggested. Correct it if needed; it stays on your device only.'),
              style: t.textTheme.bodyMedium),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('add-meaning-field'),
            controller: c,
            autofocus: widget.initial.isEmpty,
            maxLength: 80,
            decoration: InputDecoration(labelText: L('Türkçesi', 'Turkish'), border: const OutlineInputBorder()),
            onChanged: (_) => setState(() {}),
          ),
          CheckboxListTile(
            key: const ValueKey('add-meaning-suggest'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: suggest,
            onChanged: (v) => setState(() => suggest = v ?? false),
            title: Text(L('Herkesin sözlüğü için öner', 'Suggest it for everyone\'s dictionary')),
            subtitle: Text(L('GitHub\'da hazır bir öneri açılır; göndermeden önce görürsün. Kontrol edilmeden sözlüğe girmez.',
                'A ready-filled suggestion opens on GitHub; you see it before sending. It is checked before it goes in.')),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(L('Vazgeç', 'Cancel'))),
        FilledButton(
          key: const ValueKey('add-meaning-save'),
          onPressed: c.text.trim().isEmpty ? null : () => Navigator.pop(context, (c.text.trim(), suggest)),
          child: Text(L('Ekle', 'Add')),
        ),
      ],
    );
  }
}
