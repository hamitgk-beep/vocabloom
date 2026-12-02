import 'dart:convert';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data/user_db.dart';
import '../nlp/text.dart';
import '../online/ai_service.dart';
import '../nlp/word_family.dart';
import 'panel.dart';
import 'tap_text.dart';
import '../l10n.dart';
import 'word_sheet.dart';
import 'meaning_parts.dart';
import 'unverified_section.dart';
import 'ai/ai_ask_box.dart';
import 'context_sense_card.dart';
import '../nlp/context_sense.dart';

/// Opens the whole expression (phrasal verb, idiom, collocation ...) that the
/// tapped word belongs to.
/// [ctx] is null when opened from a list (dictionary, word list) instead of a book.
Future<void> showExprSheet(BuildContext context, AppState app, Expr expr, WordContext? ctx, [List<String>? words]) {
  panelApp = app;
  app.stats.logLookup('expr', expr.phrase);
  return showPanel(context, (c, sc) => ExprPanel(app: app, expr: expr, ctx: ctx, words: words ?? expr.phrase.split(' ').where((w) => !placeholderWords.contains(w)).toList(), scroll: sc), short: true);
}

class ExprPanel extends StatefulWidget {
  final AppState app;
  final Expr expr;
  final WordContext? ctx;
  final List<String> words; // the words of the expression as written in the book
  final ScrollController? scroll;
  const ExprPanel({super.key, required this.app, required this.expr, this.ctx, required this.words, this.scroll});

  @override
  State<ExprPanel> createState() => _ExprPanelState();
}

class _ExprPanelState extends State<ExprPanel> {
  List<ExprSense>? senses;

  /// The senses after the built-in meaning ([DictDb.exprDraftDetail]), with their
  /// index there (the reader's "xd:" id) and whether Hamit checked them.
  late final List<(int, ExprSense, bool)> _after = () {
    final js = app.dict.exprDraftDetail(expr.phrase, expr.cat);
    if (js == null) return const <(int, ExprSense, bool)>[];
    try {
      final list = jsonDecode(js) as List;
      return [
        for (var i = 0; i < list.length; i++)
          (i, ExprSense.fromJson((list[i] as Map).cast<String, dynamic>()), (list[i] as Map)['checked'] == true),
      ];
    } catch (_) {
      return const <(int, ExprSense, bool)>[];
    }
  }();

  /// Senses Hamit checked: shown as extra meanings after the built-in ones.
  late final List<(int, ExprSense)> extras = [for (final x in _after) if (x.$3) (x.$1, x.$2)];

  /// Unreviewed AI draft senses (own_expr, reviewed = 0): only in the closed section.
  late final List<ExprSense> drafts = [for (final x in _after) if (!x.$3) x.$2];

  /// The meaning chosen for the book's sentence.
  ContextSense? sense;
  bool fromAi = false;
  bool loading = false;
  String? error;

  AppState get app => widget.app;
  Expr get expr => widget.expr;
  String get _key => '${expr.phrase}|${expr.cat}';

  @override
  void initState() {
    super.initState();
    // Saved AI answer first, then the built-in library. Nothing waits for the
    // internet: the AI is only asked when the user presses the button.
    final cached = app.user.exprDetail(_key);
    final builtIn = cached == null ? app.dict.exprDetail(expr.phrase, expr.cat) : null;
    final js = cached ?? builtIn;
    if (js != null) {
      senses = [for (final s in (jsonDecode(js) as List)) ExprSense.fromJson((s as Map).cast<String, dynamic>())];
      fromAi = cached != null;
    }
    if (widget.ctx != null) sense = ContextSenseCard.resolveExpr(app, widget.ctx!, expr);
  }

  /// The meaning saved with a new card (its review's right answer): the
  /// sentence's meaning only when it is sure and not an unverified AI draft,
  /// otherwise the dictionary's checked meaning. A draft is never saved.
  String? get _savedMeaning {
    final s = sense;
    if (s != null && s.shown && s.cat != null && s.confidence == SenseConfidence.sure && !s.best!.unverified) return s.tr;
    return expr.tr;
  }

  /// Index of the built-in sense the card chose ("ex:phrase|cat#1" → 1).
  int? get _chosen {
    final id = sense?.best?.id;
    if (sense?.shown != true || fromAi || id == null || !id.startsWith('ex:${expr.phrase}|${expr.cat}#')) return null;
    return int.tryParse(id.substring(id.lastIndexOf('#') + 1));
  }

  Future<void> _load() async {
    final svc = AiService.fromSettings(app.user);
    if (svc == null) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await svc.exprDetail(expr.phrase, expr.cat, sentence: widget.ctx?.sentence);
      if (r.isNotEmpty) app.user.setExprDetail(_key, jsonEncode([for (final s in r) s.toJson()]));
      if (mounted) {
        setState(() {
          senses = r;
          fromAi = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  /// The plain meaning of the expression's main word, e.g. "disagree:
  /// aynı fikirde olmamak" for "disagree with".
  Widget? _headWord() {
    if (expr.cat != 'phrasal_verbs' && expr.cat != 'collocations' && expr.cat != 'prepositional_phrases') return null;
    final words = expr.phrase.split(' ');
    final w = words.firstWhere((w) => w.length > 2 && !stopWords.contains(w), orElse: () => '');
    if (w.isEmpty) return null;
    final lemma = app.primaryLemma(w);
    final info = app.dict.lookup(lemma);
    // A phrasal verb starts with a verb: use the verb senses.
    final pos = expr.cat == 'phrasal_verbs' ? 'v' : (info.senses.firstOrNull?.pos ?? 'n');
    final sense = info.senses.where((s) => s.pos == pos).firstOrNull ?? info.senses.firstOrNull;
    final trM = app.showTr ? trFor(app.dict, lemma, pos) : null;
    final enM = app.showEn || trM == null ? sense?.gloss : null;
    if (trM == null && enM == null) return null;
    final theme = Theme.of(context);
    final rest = words.where((x) => x != w).join(' ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(L('Kelimelerin düz anlamı', 'Plain meaning of the words'), style: theme.textTheme.labelLarge?.copyWith(color: theme.hintColor)),
        const SizedBox(height: 2),
        Text(rest.isEmpty ? lemma : '$lemma (+ $rest)', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        if (enM != null && enM != trM) TapText(enM, style: enStyle(theme)),
        if (trM != null) Text(trM, style: trStyle(theme)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = categoryById[expr.cat]!;
    final en = app.showEn, tr = app.showTr;
    final st = app.user.statuses[expr.phrase] ?? WordStatus.none;
    final color = theme.brightness == Brightness.dark ? Color.lerp(c.color, Colors.white, 0.35)! : c.color;

    Widget section(String t) => Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 6),
          child: Text(t.toUpperCase(), style: theme.textTheme.labelMedium?.copyWith(letterSpacing: 1.1, color: theme.hintColor)),
        );

    final children = <Widget>[
      Text(displayPhrase(expr.phrase), style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 2),
      Text(uiEnglish || (en && !tr) ? c.name : (en ? '${c.name} · ${c.tr}' : c.tr), style: TextStyle(color: color, fontWeight: FontWeight.w600)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        StatusButtons(
          status: st,
          onChanged: (s) {
            app.setWord(expr.phrase, s,
                context: widget.ctx?.sentence, book: widget.ctx?.bookTitle, meaning: _savedMeaning);
            setState(() {});
          },
        ),
        LangToggles(app: app, onChanged: () => setState(() {})),
      ]),
      if (widget.ctx != null && sense != null)
        ContextSenseCard(
          key: ValueKey('ctx-e-${expr.phrase}-${widget.ctx!.sentence.hashCode}'),
          app: app,
          result: sense!,
          ctx: widget.ctx!,
          highlight: widget.words.map((w) => w.toLowerCase()).toSet(),
        ),
      if (widget.ctx != null && sense == null) ...[
        section(L('Bu cümlede', 'In this sentence')),
        if (sense == null) SentenceText(widget.ctx!.sentence, null, highlight: widget.words.map((w) => w.toLowerCase()).toSet()),
        if (tr && widget.ctx!.sentenceTr != null) ...[
          const SizedBox(height: 6),
          Text(widget.ctx!.sentenceTr!.first, style: trStyle(theme, const TextStyle(fontStyle: FontStyle.italic), false)),
        ],
      ],
      section(L('Anlamları ve örnekler', 'Meanings and examples')),
    ];

    if (senses != null && senses!.isNotEmpty) {
      for (var i = 0; i < senses!.length; i++) {
        final s = senses![i];
        children.add(Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: color, width: 4)),
            color: s.inSentence || _chosen == i ? c.color.withValues(alpha: 0.12) : theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${i + 1}. ${en ? s.titleEn : s.titleTr}',
                style: (en ? enStyle(theme) : trStyle(theme)).copyWith(fontWeight: FontWeight.w700, fontSize: 16)),
            if (en && tr) Text(s.titleTr, style: trStyle(theme, const TextStyle(fontSize: 16))),
            if (s.inSentence || _chosen == i)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                    !s.inSentence && sense?.confidence == SenseConfidence.likely
                        ? L('Bu cümledeki olası anlamı', 'Possible meaning in this sentence')
                        : L('Bu cümledeki anlamı', 'Meaning in this sentence'),
                    style: theme.textTheme.labelSmall?.copyWith(color: color)),
              ),
            const SizedBox(height: 4),
            if (en) TapText(s.explainEn, style: enStyle(theme)),
            if (tr) Text(s.explainTr, style: trStyle(theme)),
            for (final ex in s.examples) ...[
              const SizedBox(height: 6),
              if (en || !tr) TapText('• ${ex.$1}', style: enStyle(theme, const TextStyle(fontStyle: FontStyle.italic), false)),
              if (tr) Padding(padding: EdgeInsets.only(left: en ? 12 : 0), child: Text(en ? ex.$2 : '• ${ex.$2}', style: trStyle(theme, null, false))),
            ],
          ]),
        ));
      }
      children.add(Text(
          fromAi ? L('Kaynak: yapay zekâ (cihaza kaydedildi)', 'Source: AI (saved on device)') : L('Kaynak: dahili sözlük', 'Source: built-in dictionary'),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)));
    } else {
      // Offline: the plain meaning of the main word first, because dictionaries
      // often list only the special sense ("disagree with" = upset the stomach).
      final head = _headWord();
      // Without a Turkish meaning for the expression, the plain meaning leads.
      if (head != null && expr.trShown == null) children.add(head);
      final defs = (expr.en ?? '').split('; ').where((d) => d.trim().isNotEmpty).toList();
      if (defs.isNotEmpty || expr.trShown != null) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 4),
          child: Text(head == null || expr.trShown != null ? L('Kalıbın anlamı', 'Meaning of the expression') : L('Kalıp olarak özel anlamı', 'Special meaning as an expression'),
              style: theme.textTheme.labelLarge?.copyWith(color: color)),
        ));
      }
      if (tr && expr.trShown != null) {
        children.add(Text(expr.trShown!, style: trStyle(theme, const TextStyle(fontSize: 16))));
        if (expr.trShownIsDraft) {
          children.add(Text(unverifiedAiLabel(),
              key: const ValueKey('expr-sheet-draft'), style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor, fontStyle: FontStyle.italic)));
        }
      }
      // No Turkish yet for the expression: its words one by one, so nothing is English only.
      if (tr && expr.trShown == null && head == null) {
        final g = wordGloss(app.dict, expr.phrase);
        if (g != null) children.add(Text(L('Kelime kelime: $g', 'Word by word: $g'), style: trStyle(theme)));
      }
      if (tr && expr.aiExp != null) children.add(Text(expr.aiExp!, style: trStyle(theme, null, false)));
      final defsTr = (expr.enTr ?? '').split('; ').where((d) => d.trim().isNotEmpty).toList();
      for (var i = 0; i < defs.length; i++) {
        final t = i < defsTr.length && defsTr.length == defs.length ? defsTr[i] : null;
        if (!en && tr && t == null && defsTr.isNotEmpty) continue;
        if (en || t == null) children.add(Padding(padding: const EdgeInsets.only(top: 2), child: TapText('${i + 1}. ${defs[i]}', style: enStyle(theme))));
        if (tr && t != null) children.add(Padding(padding: EdgeInsets.only(top: en ? 0 : 2, left: en ? 14 : 0), child: Text(en ? t : '${i + 1}. $t', style: trStyle(theme))));
      }
      // Turkish definitions in one piece when their number does not match the English ones.
      if (tr && defsTr.isNotEmpty && defsTr.length != defs.length) {
        children.add(Padding(padding: const EdgeInsets.only(top: 2), child: Text(defsTr.join('; '), style: trStyle(theme))));
      }
      if (tr && expr.trShown == null && defsTr.isEmpty && defs.isNotEmpty) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(L('Bu kalıbın Türkçe açıklaması henüz hazır değil; günlük sözlük güncellemeleriyle gelecek.',
                  'The Turkish explanation of this expression is not ready yet; it will come with a daily dictionary update.'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor, fontStyle: FontStyle.italic)),
        ));
      }
      // The example only with its Turkish, unless English is on.
      if (expr.ex != null && (en || expr.exTr != null)) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TapText('• ${expr.ex}', style: enStyle(theme, const TextStyle(fontStyle: FontStyle.italic), false)),
        ));
        if (tr && expr.exTr != null) {
          children.add(Padding(padding: const EdgeInsets.only(left: 12), child: Text(expr.exTr!, style: trStyle(theme, null, false))));
        }
      }
      if (head != null && expr.trShown != null) children.add(Padding(padding: const EdgeInsets.only(top: 12), child: head));
      if (defs.isEmpty && expr.trShown == null) children.add(Text(L('Sözlükte açıklama yok.', 'No explanation in the dictionary.'), style: TextStyle(color: theme.hintColor)));
      if (loading) {
        children.add(Padding(
          padding: EdgeInsets.only(top: 12),
          child: Row(children: [
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 10),
            Text(L('Anlamlar ve örnekler hazırlanıyor…', 'Preparing meanings and examples…')),
          ]),
        ));
      } else if (error == null && AiService.fromSettings(app.user) != null) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
                onPressed: _load, icon: const Icon(Icons.auto_awesome), label: Text(L('Yapay zekâ ile ayrıntılı göster', 'Show details with AI'))),
          ),
        ));
      } else if (error != null) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(error!, style: TextStyle(color: theme.colorScheme.error)),
            TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: Text(L('Tekrar dene', 'Try again'))),
          ]),
        ));
      }
    }

    // Senses Hamit checked: extra meanings after the dictionary's own, open and
    // without the "unverified" label.
    if (extras.isNotEmpty) {
      // After the dictionary's meaning they are extras; alone they are its meanings.
      final builtIn = (senses?.isNotEmpty ?? false) || expr.tr != null;
      children.add(section(builtIn ? L('Ek anlamlar', 'More meanings') : L('Örnekleriyle anlamları', 'Meanings with examples')));
      final chosen = sense?.shown == true ? sense?.best?.id : null;
      for (var j = 0; j < extras.length; j++) {
        final (i, s) = extras[j];
        final here = chosen == 'xd:${expr.phrase}|${expr.cat}#$i';
        children.add(Container(
          key: ValueKey('expr-extra-$j'),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: color, width: 4)),
            color: here ? c.color.withValues(alpha: 0.12) : theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${j + 1}. ${tr || s.titleEn.isEmpty ? s.titleTr : s.titleEn}',
                style: trStyle(theme).copyWith(fontWeight: FontWeight.w700, fontSize: 16)),
            if (here)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(L('Bu cümledeki olası anlamı', 'Possible meaning in this sentence'),
                    style: theme.textTheme.labelSmall?.copyWith(color: color)),
              ),
            if (tr && s.explainTr.isNotEmpty) Text(s.explainTr, style: trStyle(theme, const TextStyle(fontStyle: FontStyle.italic), false)),
            for (final ex in s.examples)
              if (ex.$1.isNotEmpty) ...[
                const SizedBox(height: 6),
                if (en || !tr || ex.$2.isEmpty) TapText('• ${ex.$1}', style: enStyle(theme, const TextStyle(fontStyle: FontStyle.italic), false)),
                if (tr && ex.$2.isNotEmpty)
                  Padding(padding: EdgeInsets.only(left: en ? 12 : 0), child: Text(en ? ex.$2 : '• ${ex.$2}', style: trStyle(theme, null, false))),
              ],
          ]),
        ));
      }
      children.add(Text(L('Kaynak: sözlük editörünün kontrol ettiği anlamlar', 'Source: meanings checked by the dictionary editor'),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)));
    }

    // Unreviewed AI drafts: closed and labelled, after the checked meanings.
    if (drafts.isNotEmpty) {
      children.add(UnverifiedAiSection(
        key: ValueKey('unverified-ai-e-${expr.phrase}'),
        count: drafts.length,
        children: () => [
          for (var i = 0; i < drafts.length; i++)
            SenseTile(
              number: i + 1,
              tr: drafts[i].titleTr,
              en: drafts[i].titleEn.isEmpty || drafts[i].titleEn == drafts[i].titleTr ? null : drafts[i].titleEn,
              exEn: drafts[i].examples.firstOrNull?.$1,
              exTr: drafts[i].examples.firstOrNull?.$2,
              divider: i > 0,
            ),
        ],
      ));
    }

    // Real sentences with translations (Tatoeba), offline.
    final exs = app.dict.examples('${expr.phrase}|${expr.cat}');
    if (exs.isNotEmpty) {
      children.add(section(L('Çevirili örnek cümleler', 'Example sentences with translations')));
      for (final (e, t) in exs) {
        children.add(Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TapText('• $e', style: enStyle(theme, const TextStyle(fontStyle: FontStyle.italic), false)),
            if (tr) Padding(padding: const EdgeInsets.only(left: 12), child: Text(t, style: trStyle(theme, null, false))),
          ]),
        ));
      }
    }

    // "Yapay zekâya sor" with the learner's own key.
    children.add(AiAskBox(
      key: ValueKey('ai-ask-e-${expr.phrase}'),
      app: app,
      title: L('Yapay zekâya sor', 'Ask the AI'),
      suggestions: [
        L('Bu kalıbı detaylı anlat', 'Explain this expression in detail'),
        L('Başka örnek cümle ver', 'Give more example sentences'),
      ],
      about: 'Kalıp: ${expr.phrase}${expr.trShown == null ? '' : '\nTürkçesi: ${expr.trShown}'}'
          '${widget.ctx == null ? '' : '\nOkuduğu cümle: "${widget.ctx!.sentence}"'}',
    ));

    // The single words of the expression.
    children.add(section(L('Kalıptaki kelimeler', 'Words in the expression')));
    children.add(Wrap(spacing: 8, runSpacing: 8, children: [
      for (final w in widget.words)
        ActionChip(
          label: Text(w),
          onPressed: () => showWordSheet(context, app, w, ctx: widget.ctx),
        ),
    ]));

    return ListView(controller: widget.scroll, padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: children);
  }
}
