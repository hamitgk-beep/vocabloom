import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../l10n.dart';
import '../../online/ai_service.dart';
import '../../online/meaning_report.dart';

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

/// Where an AI meaning came from, for the report: `ai:<provider>:<model>`
/// (e.g. `ai:openai:gpt-4o-mini`), or `ai` when the service is not known.
String aiSource(AppState app) {
  try {
    final c = AiService.fromSettings(app.user)?.cfg;
    return c == null ? 'ai' : 'ai:${c.provider.id}:${c.model}';
  } catch (_) {
    return 'ai';
  }
}

/// "Sözlüğe ekle ve bildir" under an AI word answer: the learner checks (and
/// may edit) the Turkish, which is kept in their own dictionary on this device
/// and reported to the developer (no account; sent when there is a
/// connection, see meaning_report.dart). The shared dictionary changes only
/// after a person checks the report.
class AddMeaningButton extends StatelessWidget {
  final AppState app;
  final String lemma;
  final String answer;

  /// The dictionary's English definition, if any (goes with the report).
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
          label: Text(L('Sözlüğe ekle ve bildir', 'Add to dictionary and report')),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final proposed = aiTurkishMeaning(answer) ?? '';
    final tr = await showDialog<String>(context: context, builder: (_) => _AddMeaningDialog(lemma: lemma, initial: proposed));
    if (tr == null) return;
    app.user.saveUserMeaning(lemma, tr, en: en, source: aiSource(app));
    onSaved();
    unawaited(sendPendingMeanings(app.user));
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
          Text(L('Yapay zekânın önerdiği Türkçe. Gerekirse düzelt.', 'The Turkish the AI suggested. Correct it if needed.'),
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
          Text(
            L('Senin sözlüğüne hemen eklenir. Kelime ve Türkçesi bize de gönderilir (kişisel bilgi ve kitap metni gönderilmez) ve sonraki bir güncellemede "yapay zekâ taslağı" olarak herkesin sözlüğüne girer; sözlükle aynı lisansla (CC BY-SA 4.0) paylaşılır.',
                'It is added to your dictionary right away. The word and its Turkish are also sent to us (no personal data, no book text) and go into everyone\'s dictionary as an AI draft in a later update, under the dictionary\'s licence (CC BY-SA 4.0).'),
            style: t.textTheme.bodySmall,
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(L('Vazgeç', 'Cancel'))),
        FilledButton(
          key: const ValueKey('add-meaning-save'),
          onPressed: c.text.trim().isEmpty ? null : () => Navigator.pop(context, c.text.trim()),
          child: Text(L('Ekle ve bildir', 'Add and report')),
        ),
      ],
    );
  }
}
