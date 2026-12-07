import 'dart:convert';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data/dict_db.dart';
import '../data/user_db.dart';
import '../nlp/text.dart';
import '../nlp/word_family.dart';
import '../ai/tutor.dart';
import '../online/ai_service.dart';
import '../ai/device_translate.dart';
import 'ai/add_meaning.dart';
import 'ai/ai_ask_box.dart';
import 'ai/device_translation.dart';
import 'ai/local_ai_card.dart';
import 'expr_sheet.dart';
import 'panel.dart';
import 'tap_text.dart';
import 'context_sense_card.dart';
import '../nlp/context_sense.dart';
import '../l10n.dart';
import '../mt/offline_mt.dart';
import 'paragraph_view.dart';
import 'meaning_parts.dart';
import 'theme.dart';
import 'tr_word_sheet.dart';
import 'roots_page.dart';
import '../tts/speech.dart';
import '../tts/voice_ui.dart';

/// Context in which a word was tapped (null when opened from a list).
class WordContext {
  final String sentence;
  final List<Token> sentenceTokens;
  final int indexInSentence;
  final List<Match> matches; // expressions covering the token
  final List<String>? sentenceTr;
  final int? bookId;
  final String? bookTitle;

  /// Paragraph the sentence is in, and the sentences around it (context
  /// meanings and the AI question use them).
  final int? paraId;
  final String? prevSentence;
  final String? nextSentence;
  WordContext(this.sentence, this.sentenceTokens, this.indexInSentence, this.matches, this.sentenceTr, this.bookId, this.bookTitle, {this.paraId, this.prevSentence, this.nextSentence});

  /// Id of the text for the meaning cache: book and paragraph.
  String get contentId => 'b${bookId ?? 0}:p${paraId ?? 0}';
}

/// Builds the context for token [ti] of paragraph [para].
WordContext buildContext(AppState app, Para para, ParaAnalysis a, int ti, {int? bookId, String? bookTitle}) {
  final s = sentenceAt(para.text, a.tokens, ti, ranges: a.sentences);
  final sentTokens = s.tokens;
  final idx = ti - s.first;
  // The expressions on this word, their words counted inside the sentence
  // like [WordContext.indexInSentence] (the paragraph counts them from its
  // own start, which is another number in every sentence but the first).
  final matches = [
    for (final m in a.matches)
      if (m.tokens.contains(ti) && m.tokens.every((x) => x >= s.first && x < s.first + sentTokens.length)) Match(m.expr, [for (final x in m.tokens) x - s.first]),
  ];
  final sentence = s.text;
  // The saved Turkish is looked up by the English sentence itself, never by
  // its position in the paragraph: a position can point at another sentence
  // when the boundaries or the text changed since the translation was made.
  final saved = app.user.paraTranslation(para.id)?.forSentence(sentence);
  final sTr = saved != null && plausibleTranslation(sentence, saved) ? [saved] : null;
  return WordContext(sentence, sentTokens, idx, matches, sTr, bookId, bookTitle, paraId: para.id, prevSentence: s.prev, nextSentence: s.next);
}

/// Whether a saved Turkish translation can belong to [en]: translations saved
/// by older versions could slip onto a neighbouring sentence when the AI
/// joined two sentences, and then are far longer or shorter than the English.
bool plausibleTranslation(String en, String tr) {
  if (tr.trim().isEmpty) return false;
  final a = en.trim().length, b = tr.trim().length;
  if (a < 12) return true;
  final ratio = b / a;
  return ratio >= 0.45 && ratio <= 2.2;
}

Future<void> showWordSheet(BuildContext context, AppState app, String surface, {WordContext? ctx, String? lemma}) {
  panelApp = app;
  app.stats.logLookup('word', lemma ?? surface);
  if (app.learnTurkish) {
    return showPanel(context, (c, sc) => TrWordPanel(app: app, surface: surface, ctx: ctx, lemma: lemma, scroll: sc), short: true);
  }
  return showPanel(context, (c, sc) => WordPanel(app: app, surface: surface, ctx: ctx, lemma: lemma, scroll: sc), short: true);
}

class WordPanel extends StatefulWidget {
  final AppState app;
  final String surface;
  final String? lemma;
  final WordContext? ctx;
  final ScrollController? scroll;
  const WordPanel({super.key, required this.app, required this.surface, this.ctx, this.lemma, this.scroll});

  @override
  State<WordPanel> createState() => _WordPanelState();
}

class _WordPanelState extends State<WordPanel> {
  late String lemma;
  late WordInfo info;
  WordInfo? surfaceInfo;
  String? corrected; // the dictionary word shown for a misspelt one
  Sense? best;

  /// The meaning chosen for the book's sentence (null when opened from a list
  /// or when the engine could not run).
  ContextSense? sense;
  List<String> bookExamples = [];

  @override
  void initState() {
    super.initState();
    final app = widget.app;
    final lower = widget.surface.toLowerCase().replaceAll('’', "'");
    // The same base form the context picker and the hover bubble use
    // ("things" is thing, "only" is only); the wider list is the fallback
    // for words only the learner's own dictionary knows.
    final forms = [for (final b in app.dict.baseForms(lower)) b.lemma];
    final cands = [...forms, ...app.dict.lemmatizer.lemmas(lower).where((l) => !forms.contains(l))];
    // A capitalised word with a row of its own ("China" is Çin, "china" porselen).
    final capital = widget.lemma == null ? app.dict.capitalEntry(widget.surface, opensSentence: widget.ctx?.indexInSentence == 0) : null;
    lemma = widget.lemma ?? capital ?? cands.first;
    info = app.dict.lookup(lemma);
    if (info.isEmpty) {
      for (final c in cands) {
        final i = app.dict.lookup(c);
        if (!i.isEmpty) {
          lemma = c;
          info = i;
          break;
        }
      }
    }
    // A misspelling in the book ("overwhelmn"): show the closest dictionary
    // word instead of "not found". Not for names ("Harry" is not "hurry"):
    // a capitalised word only counts at the start of a sentence.
    final ctx0 = widget.ctx;
    final named = widget.surface.isNotEmpty && widget.surface[0] != widget.surface[0].toLowerCase() && (ctx0 == null || ctx0.indexInSentence != 0);
    // A closed compound the dictionary writes as two words ("seafloor" is sea floor).
    if (info.isEmpty && widget.lemma == null) {
      final c = app.dict.compoundEntry(lower);
      if (c != null) {
        lemma = c;
        info = app.dict.lookup(c);
      }
    }
    if (info.isEmpty && widget.lemma == null && !named && (ctx0?.matches.isEmpty ?? true)) {
      final fix = app.dict.closestWord(lower);
      if (fix != null) {
        corrected = fix;
        lemma = fix;
        info = app.dict.lookup(fix);
      }
    }
    if (lower != lemma && lower != lemma.toLowerCase() && cands.contains(lower)) {
      final si = app.dict.lookup(lower);
      if (!si.isEmpty) surfaceInfo = si;
    }
    final ctx = widget.ctx;
    // The context engine knows the lower-case words only: it would pick a
    // sense of "china" for "China". A capitalised row shows its own list.
    final capitalRow = lemma != lemma.toLowerCase();
    if (ctx != null && !capitalRow) best = app.dict.bestSense(info, ctx.sentenceTokens, ctx.indexInSentence);
    if (ctx != null && !capitalRow) {
      sense = ContextSenseCard.resolve(app, ctx, lemma: lemma);
      // The sense list below marks the meaning the card chose.
      final id = sense?.best?.id;
      if (sense?.shown == true && sense!.cat == null && id != null && id.startsWith('wn:')) {
        final syn = int.tryParse(id.substring(3));
        for (final s in [...info.senses, ...?surfaceInfo?.senses]) {
          if (s.synId == syn) best = s;
        }
      }
    }
    if (ctx?.bookId != null) {
      final forms = <String>{lemma, '${lemma}s', '${lemma}es', '${lemma}ed', '${lemma}d', '${lemma}ing', lower};
      if (lemma.endsWith('e')) forms.add('${lemma.substring(0, lemma.length - 1)}ing');
      for (final r in app.dict.db.select('SELECT form FROM exc WHERE lemma=?', [lemma])) {
        forms.add(r['form'] as String);
      }
      bookExamples = app.user.findSentences(ctx!.bookId!, forms, exclude: ctx.sentence);
    }
  }

  /// Main Turkish meaning: the sense used in this sentence, otherwise the
  /// dictionary's first meaning ("unfortunate" -> "talihsiz, bahtsız").
  String? get _trMain {
    if (best != null && best!.tr.isNotEmpty) return best!.tr.take(3).join(', ');
    final bestPos = best?.pos;
    if (info.trFreeDict.isNotEmpty) {
      // FreeDict lists the most common meaning first; skip "... kimse" style
      // noun readings when the sentence uses the word as an adjective.
      final list = info.trFreeDict;
      // A noun or adjective in the sentence never gets a verb meaning
      // ("a golf course" is not "akmak"), and a verb gets a verb meaning.
      final fit = bestPos == null ? list : list.where((t) => DictDb.isTrVerb(t) == (bestPos == 'v')).toList();
      final pool = fit.isEmpty ? list : fit;
      final pick = bestPos == 'a' || bestPos == 's' ? pool.firstWhere((t) => !t.contains('kimse') && !t.contains('kişi'), orElse: () => pool.first) : pool.first;
      return pick.split(RegExp(r'[,;]')).map((x) => x.trim()).where((x) => x.isNotEmpty).take(3).join(', ');
    }
    return _selfExprTr;
  }

  /// Turkish of a matched single-word expression that is this word itself
  /// (conjunctions like "though", discourse markers like "however").
  String? get _selfExprTr {
    for (final m in widget.ctx?.matches ?? const []) {
      if (m.expr.phrase == lemma && m.expr.trShown != null) return m.expr.trShown;
    }
    return null;
  }

  /// Turkish of the meaning chosen for this sentence, when the card shows one
  /// for this word itself (not for an expression it is part of).
  String? get _ctxTr => sense != null && sense!.shown && sense!.cat == null && sense!.headword == lemma ? sense!.tr : null;

  /// "Well, my boy ...", "So, what now?": a word that opens the sentence and
  /// is followed by a comma is used as an interjection or discourse marker.
  /// When the sense engine finds no meaning, that use is shown: the own
  /// dictionary's interjection sense, or the matched expression of the word.
  late final ({String tr, String pos, String? note})? opener = () {
    final ctx = widget.ctx;
    if (ctx == null || sense?.shown == true) return null;
    final i = ctx.indexInSentence;
    if (i < 0 || i >= ctx.sentenceTokens.length) return null;
    final t = ctx.sentenceTokens[i];
    final at = ctx.sentence.toLowerCase().replaceAll('’', "'").indexOf(t.lower);
    if (at < 0) return null;
    final before = ctx.sentence.substring(0, at);
    final after = ctx.sentence.substring(at + t.text.length).trimLeft();
    final opens = i == 0 && RegExp(r'''^[\s'"‘“(\[—–-]*$''').hasMatch(before) && after.startsWith(',');
    if (opens) {
      for (final o in own) {
        if (o.pos == 'ünlem') return (tr: o.tr, pos: 'ünlem', note: o.note.isEmpty ? null : o.note);
      }
    }
    for (final m in ctx.matches) {
      if (m.tokens.length == 1 && m.expr.phrase == lemma && m.expr.trShown != null && (opens || m.expr.cat != 'discourse_markers')) {
        return (tr: m.expr.trShown!, pos: opens ? 'ünlem' : '', note: null);
      }
    }
    // Only an unreviewed AI draft has the interjection: shown (Hamit asked for
    // no "unverified AI" labels, 2026-12-03).
    if (opens) {
      for (final o in drafts) {
        if (o.pos == 'ünlem') return (tr: o.tr, pos: 'ünlem', note: o.note.isEmpty ? null : o.note);
      }
    }
    return null;
  }();

  /// The meaning saved with a new card, which its review asks as the right
  /// answer: the meaning chosen for the sentence only when it is sure and not
  /// an unverified AI draft; with no sentence, the dictionary's checked first
  /// meaning. Otherwise nothing is saved and the review decides (it never
  /// grades a guess as the right answer).
  String? get _savedMeaning {
    final s = sense;
    final ctx = widget.ctx;
    if (ctx == null) return _trMain;
    if (_ctxTr != null && s!.confidence == SenseConfidence.sure && !s.best!.unverified) {
      // Task 5J: not when the word may be part of an expression of the
      // sentence whose Turkish does not carry this meaning ("run" in "on the
      // run"): the review would not grade it either ([SenseEngine.cardBlocker]).
      try {
        if (widget.app.senses.cardBlocker(ctx.sentence, ctx.sentenceTokens, lemma, answer: _ctxTr) != null) return null;
      } catch (_) {
        return null;
      }
      return _ctxTr;
    }
    return null;
  }

  void _set(String key, WordStatus st) {
    widget.app.setWord(key, st, context: widget.ctx?.sentence, book: widget.ctx?.bookTitle, meaning: key == lemma ? _savedMeaning : null);
    setState(() {});
  }

  /// The learner's own meaning ("Sözlüğe ekle ve bildir"), with a button to remove it.
  Widget _userMeaningBox(({String tr, String? en, String source}) mine, String? gloss) {
    final app = widget.app;
    final theme = Theme.of(context);
    return MeaningBox(
      key: const ValueKey('user-meaning-box'),
      label: L('SÖZLÜĞÜMDEKİ ANLAMI', 'IN MY DICTIONARY'),
      tr: mine.tr,
      note: mine.source.startsWith('ai')
          ? L('Senin eklediğin anlam (yapay zekâ cevabından)', 'A meaning you added (from an AI answer)')
          : L('Senin eklediğin anlam', 'A meaning you added'),
      en: mine.en ?? gloss,
      extra: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const ValueKey('user-meaning-remove'),
            style: TextButton.styleFrom(foregroundColor: onGold(theme)),
            onPressed: () => setState(() => app.user.removeUserMeaning(lemma)),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: Text(L('Sözlüğümden kaldır', 'Remove from my dictionary')),
          ),
        ),
      ],
    );
  }

  /// The own dictionary's senses of the word (Turkish, English definition,
  /// a translated example each).
  late final List<OwnSense> own = widget.app.dict.ownSenses(lemma);

  /// Unreviewed AI drafts of the word: only in the closed, labelled section,
  /// and as the main meaning only when nothing checked has Turkish for it.
  late final List<OwnSense> drafts = widget.app.dict.draftSenses(lemma);
  bool familyOpen = false;

  /// Index in [own] of the meaning shown at the top, so it is not listed again.
  int? get _ownShown {
    final id = sense?.shown == true && sense!.cat == null && sense!.best?.unverified != true ? sense!.best?.id : null;
    if (id != null && id.startsWith('ow:$lemma#')) return int.tryParse(id.substring(id.indexOf('#') + 1));
    final shownTr = sense?.shown == true && sense!.cat == null ? sense!.tr : null;
    if (shownTr == null) return null;
    for (var i = 0; i < own.length; i++) {
      if (own[i].tr.split(RegExp(r'[,;]')).map((x) => x.trim()).any(shownTr.split(', ').contains)) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final theme = Theme.of(context);
    final ctx = widget.ctx;
    final st = app.user.statuses[lemma] ?? WordStatus.none;

    // Irregular verb: the header keeps the tapped form ("found") and the
    // V1/V2/V3 row under it shows the whole verb with that form in bold.
    final surface = widget.surface.toLowerCase().replaceAll('’', "'");
    final verbForms = app.dict.irregular[lemma];
    final head = verbForms != null && verbForms.contains(surface) ? surface : lemma;
    final cardPos = sense?.shown == true && sense!.cat == null ? sense!.best?.pos : null;
    final pos = cardPos ?? (opener != null && opener!.pos.isNotEmpty ? opener!.pos : null) ?? (ctx == null && own.isNotEmpty ? own.first.pos : best?.pos);
    final card = ctx != null && sense != null && opener == null;

    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.only(right: 40),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              head,
              style: TextStyle(fontFamily: readingFont, fontSize: 34, fontWeight: FontWeight.w700, height: 1.1, color: theme.colorScheme.onSurface),
            ),
            if (Speech.supported) SpeakButton(head, key: ValueKey('say-$head'), tooltip: L('Telaffuzu dinle', 'Hear the pronunciation'), size: 26),
            if (surface != head) Text('(${widget.surface})', style: theme.textTheme.titleMedium?.copyWith(color: theme.hintColor)),
            if (pos != null && posLabel(pos).isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: goldSoft(theme), borderRadius: BorderRadius.circular(20)),
                child: Text(
                  posLabel(pos),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: theme.colorScheme.primary),
                ),
              ),
          ],
        ),
      ),
      if (corrected != null)
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 2),
          child: Row(
            children: [
              Icon(Icons.spellcheck, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  L(
                    '"${widget.surface}" sözlükte yok, yazım hatası olabilir. Bunu mu demek istediniz: $corrected',
                    '"${widget.surface}" is not in the dictionary; it may be a typo. Did you mean: $corrected',
                  ),
                  style: TextStyle(color: theme.hintColor, fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      if (verbForms != null) VerbFormsRow(forms: verbForms, tapped: surface),
    ];

    // ---------------- to learn / learned: right under the meaning, so the
    // short panel shows it without scrolling.
    final statusRow = Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        children: [
          Expanded(
            child: PanelPill(
              key: const ValueKey('word-learning'),
              icon: st == WordStatus.learning ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
              label: L('Öğreneceğim', 'To learn'),
              color: st == WordStatus.learning ? learningColor : null,
              fill: st == WordStatus.learning ? learningColor.withValues(alpha: 0.2) : null,
              onPressed: () => _set(lemma, st == WordStatus.learning ? WordStatus.none : WordStatus.learning),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: PanelPill(
              key: const ValueKey('word-learned'),
              icon: st == WordStatus.learned ? Icons.check_circle_rounded : Icons.check_circle_outline,
              label: L('Öğrendim', 'Learned'),
              color: st == WordStatus.learned ? learnedColor : null,
              fill: st == WordStatus.learned ? learnedColor.withValues(alpha: 0.2) : null,
              onPressed: () => _set(lemma, st == WordStatus.learned ? WordStatus.none : WordStatus.learned),
            ),
          ),
        ],
      ),
    );

    // ---------------- the meaning here, and the book's sentence
    final mainOwn = own.isEmpty ? null : own.first;
    String? draftMainTr; // a draft shown as the main meaning (not listed again below)
    // A meaning the learner added to their own dictionary ("Sözlüğe ekle ve bildir").
    final mine = app.user.userMeaning(lemma);
    if (card) {
      if (mine != null) children.add(_userMeaningBox(mine, best?.gloss));
      children.add(
        ContextSenseCard(
          key: ValueKey('ctx-${ctx.contentId}-${ctx.sentence.hashCode}-${ctx.indexInSentence}'),
          app: app,
          result: sense!,
          ctx: ctx,
          highlight: {widget.surface.toLowerCase(), if (sense!.cat != null) ...sense!.headword.split(' ')},
          actions: statusRow,
          onUserMeaning: () => setState(() {}),
        ),
      );
    } else {
      // The own dictionary's first (verified) meaning is the word's main one.
      final trMain0 = opener?.tr ?? mainOwn?.tr ?? _trMain;
      // Nothing checked has Turkish for it: the AI draft's first meaning, labelled.
      final draftMain = trMain0 == null ? drafts.firstOrNull : null;
      draftMainTr = draftMain?.tr;
      final trMain = trMain0 ?? draftMain?.tr;
      // A meaning the learner added to their own dictionary ("Sözlüğe ekle ve bildir").
      if (trMain != null) {
        children.add(
          MeaningBox(
            key: const ValueKey('word-meaning-box'),
            label: ctx != null ? L('BU CÜMLEDEKİ ANLAMI', 'MEANING IN THIS SENTENCE') : L('ANLAMI', 'MEANING'),
            tr: trMain,
            note: draftMain != null ? null : (opener?.note ?? (opener == null && mainOwn?.wk == true ? wiktionaryCheckedLabel() : null)),
            en: opener != null ? null : (mainOwn != null ? mainOwn.en : (draftMain != null && draftMain.en.isNotEmpty ? draftMain.en : best?.gloss)),
          ),
        );
        if (mine != null) children.add(_userMeaningBox(mine, best?.gloss));
      } else if (mine != null) {
        children.add(_userMeaningBox(mine, best?.gloss));
      } else if (LocalAiCard.available(app)) {
        // The learner's own (often paid) AI key is used only on a tap; the
        // free on-device translation is shown meanwhile where there is one.
        if (!info.isEmpty) children.add(DeviceTranslation(key: ValueKey('mt-$lemma'), app: app, text: lemma, style: theme.textTheme.titleLarge));
        children.add(
          LocalAiCard(
            key: ValueKey('ai-word-$lemma'),
            app: app,
            cacheKey: 'word:$lemma|${ctx?.sentence ?? ''}',
            title: L('Yapay zekâ: Türkçe anlamı', 'AI: meaning in Turkish'),
            button: L('Yapay zekâ ile açıkla', 'Explain with AI'),
            run: () => Tutor.of(app).wordMeaning(lemma, sentence: ctx?.sentence, gloss: best?.gloss ?? info.senses.firstOrNull?.gloss, turkish: null),
            footer: (text) => AddMeaningButton(
              app: app,
              lemma: lemma,
              answer: text,
              en: best?.gloss ?? info.senses.firstOrNull?.gloss,
              onSaved: () => setState(() {}),
            ),
          ),
        );
      } else if (!info.isEmpty) {
        children.add(DeviceTranslation(key: ValueKey('mt-$lemma'), app: app, text: lemma, style: theme.textTheme.titleLarge));
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              L('Bu kelimenin sözlükte Türkçesi yok. Aşağıdaki "Yapay zekâya sor" ile öğrenebilirsin.', 'The dictionary has no Turkish for this word. Use "Ask the AI" below.'),
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor),
            ),
          ),
        );
      }
      children.add(statusRow);
      if (ctx != null) {
        children.add(PanelHeading(L('KİTAPTAKİ CÜMLE', 'SENTENCE IN THE BOOK')));
        children.add(BookSentenceCard(app: app, ctx: ctx, highlight: {widget.surface.toLowerCase()}));
      }
    }

    // ---------------- expressions this word is part of here
    // (an irregular verb's own entry is the V1/V2/V3 row above; each once)
    final seen = <String>{};
    final exprs = [
      for (final m in ctx?.matches ?? const <Match>[])
        if (m.expr.cat != 'irregular_verbs' && seen.add('${m.expr.phrase}|${m.expr.cat}')) m.expr,
    ];
    if (ctx != null && exprs.isNotEmpty) {
      children.add(PanelHeading(L('BU CÜMLEDEKİ KALIPLAR', 'EXPRESSIONS IN THIS SENTENCE')));
      for (final e in exprs) {
        children.add(ExprCard(app: app, expr: e, ctx: ctx, onChanged: () => setState(() {})));
      }
    }

    // ---------------- the other meanings: Turkish first, never English alone
    final tiles = <Widget>[];
    final hasTop = card ? sense!.shown : (opener != null || _trMain != null || mainOwn != null || drafts.isNotEmpty);
    void tile(String? p, String tr, String? en, String? exEn, String? exTr) =>
        tiles.add(SenseTile(number: tiles.length + (hasTop ? 2 : 1), pos: p, tr: tr, en: en, exEn: exEn, exTr: exTr, divider: tiles.isNotEmpty));
    final openerOwn = opener == null ? -1 : own.indexWhere((o) => o.tr == opener!.tr);
    final topShown = card ? (sense!.shown && sense!.cat == null ? _ownShown : null) : (opener != null ? (openerOwn < 0 ? null : openerOwn) : (mainOwn != null ? 0 : null));
    // Only senses checked against Wiktionary (no person's check): the WordNet
    // meanings stay listed after them, so nothing the panel showed before is lost.
    final ownOnlyWk = own.isNotEmpty && own.every((o) => o.wk);
    if (own.isNotEmpty) {
      for (var i = 0; i < own.length; i++) {
        if (i == topShown) continue;
        final o = own[i];
        tile([posLabel(o.pos), if (o.note.isNotEmpty) o.note, if (o.wk) wiktionaryCheckedLabel()].join(' · '), o.tr, o.en, o.ex, o.ex.isEmpty ? null : o.exTr);
      }
    }
    if (own.isEmpty || ownOnlyWk) {
      // WordNet meanings that have Turkish, then the plain list.
      final shownTr = card ? sense!.tr : _trMain;
      String n(String t) => t.trim().toLowerCase();
      final seenTr = {for (final o in own) for (final t in o.tr.split(RegExp('[,;]'))) n(t)};
      final before = tiles.length;
      for (final x in app.dict.byUse(lemma, info.senses).take(12)) {
        if (x.tr.isEmpty) continue;
        final t = x.tr.take(3).join(', ');
        if (t == shownTr) continue;
        if (x.tr.take(3).every((y) => seenTr.contains(n(y)))) continue;
        tile(posLabel(x.pos), t, x.gloss, x.examples.firstOrNull, x.examplesTr.firstOrNull);
      }
      if (own.isEmpty && tiles.length == before) {
        for (final t in info.trFreeDict.take(8)) {
          if (t == shownTr) continue;
          tile(null, t, null, null, null);
        }
      }
    }
    // Unreviewed AI drafts: after the checked meanings, in the same list and
    // without an "unverified AI" label (Hamit's choice, 2026-12-03). The one
    // already shown as the main meaning is not repeated.
    for (final o in drafts) {
      if (o.tr == draftMainTr) continue;
      tile([posLabel(o.pos), if (o.note.isNotEmpty) o.note].join(' · '), o.tr, o.en.isEmpty ? null : o.en, o.ex.isEmpty ? null : o.ex,
          o.ex.isEmpty ? null : o.exTr);
    }
    if (tiles.isNotEmpty) {
      children.add(PanelHeading(hasTop ? L('DİĞER ANLAMLARI', 'OTHER MEANINGS') : L('ANLAMLARI', 'MEANINGS')));
      children.add(
        PanelCard(
          padding: const EdgeInsets.fromLTRB(14, 0, 12, 0),
          child: Column(children: tiles),
        ),
      );
    }
    if (surfaceInfo != null && surfaceInfo!.trFreeDict.isNotEmpty) {
      children.add(PanelHeading(L('"${widget.surface}" BİÇİMİ', 'THE FORM "${widget.surface}"')));
      children.add(
        PanelCard(
          child: LangLine(en: false, child: Text(surfaceInfo!.trFreeDict.take(4).join('; '), style: panelTrStyle(theme))),
        ),
      );
    }

    // ---------------- the same word in other letters: "China" (Çin) under
    // "china" (porselen) and back, so a capital at the start of a sentence
    // or a search for the lower-case word still reaches it.
    final others = [
      if (lemma != lemma.toLowerCase() && !app.dict.lookup(lemma.toLowerCase()).isEmpty) lemma.toLowerCase(),
      for (final c in app.dict.capitalRows(lemma)) if (c != lemma) c,
    ];
    if (others.isNotEmpty) {
      children.add(PanelHeading(L('BAŞKA YAZILIŞLA', 'WRITTEN DIFFERENTLY')));
      children.add(PanelCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final o in others)
              InkWell(
                onTap: () => showWordSheet(context, app, o, lemma: o),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      Text(o, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: LangLine(
                          en: false,
                          child: Text(app.dict.lookup(o).trFreeDict.take(2).join('; '), style: panelTrStyle(theme), overflow: TextOverflow.ellipsis),
                        ),
                      ),
                      Icon(Icons.chevron_right, color: theme.hintColor),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ));
    }

    // ---------------- example sentences with their Turkish (when the own
    // dictionary has none for this word)
    if (own.isEmpty) {
      final exs = app.dict.examples('w:$lemma', limit: 2);
      if (exs.isNotEmpty) {
        children.add(PanelHeading(L('ÖRNEK CÜMLELER', 'EXAMPLE SENTENCES')));
        children.add(
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var k = 0; k < exs.length; k++) ...[
                  if (k > 0) const SizedBox(height: 14),
                  LangLine(en: true, child: TapText(exs[k].$1, style: panelEnStyle(theme, size: 14.5))),
                  const SizedBox(height: 4),
                  LangLine(en: false, child: Text(exs[k].$2, style: panelTrStyle(theme, size: 14.5))),
                  ExampleCredit(app.dict.exampleCredit('w:$lemma', exs[k].$1)),
                ],
              ],
            ),
          ),
        );
      }
    }

    // ---------------- another sentence from the book, only with its Turkish
    if (bookExamples.isNotEmpty && (DeviceTranslate.instance.ready(app.user) || OfflineMt.instance.active(app.user))) {
      final s0 = bookExamples.first;
      children.add(PanelHeading(L('KİTAPTAN BAŞKA BİR CÜMLE', 'ANOTHER SENTENCE FROM THE BOOK')));
      children.add(
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LangLine(
                en: true,
                child: TapText(s0, style: panelEnStyle(theme), highlight: {lemma, widget.surface.toLowerCase()}),
              ),
              const LangDivider(),
              LangLine(
                en: false,
                child: DeviceTranslation(key: ValueKey('mt-b-$s0'), app: app, text: s0, sentence: true, style: panelTrStyle(theme)),
              ),
            ],
          ),
        ),
      );
    }

    // ---------------- the word's Latin / Greek root, when the root list has it
    if (!app.learnTurkish) children.add(WordRootCard(key: ValueKey('root-$lemma'), app: app, lemma: lemma));

    // ---------------- word family, opened on request
    children.add(
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Material(
          color: theme.brightness == Brightness.dark ? const Color(0x0EFFECCD) : Color.lerp(theme.colorScheme.surfaceContainerLowest, Colors.white, 0.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: theme.brightness == Brightness.dark ? const Color(0x1CFFE6BE) : theme.colorScheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('word-family'),
            onTap: () => setState(() => familyOpen = !familyOpen),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
              child: Row(
                children: [
                  Icon(Icons.account_tree_outlined, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(L('Kelime ailesi', 'Word Family'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                  ),
                  Icon(familyOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: theme.colorScheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (familyOpen) children.add(WordFamilyView(app: app, lemma: lemma, key: ValueKey(lemma)));

    // ---------------- one AI question box when there is no book sentence
    // (the sentence card has its own "Ask the AI")
    if (!card) {
      children.add(
        AiAskBox(
          key: ValueKey('ai-ask-$lemma'),
          app: app,
          title: L('Yapay zekâya sor', 'Ask the AI'),
          suggestions: [
            L('Bu kelimeyi detaylı anlat', 'Explain this word in detail'),
            if (ctx != null) L('Bu cümlede ne anlama geliyor?', 'What does it mean in this sentence?'),
            L('Başka örnek cümle ver', 'Give more example sentences'),
            L('Benzer kelimelerden farkı ne?', 'How is it different from similar words?'),
          ],
          about:
              'Kelime: $lemma\n'
              '${(best?.gloss ?? info.senses.firstOrNull?.gloss) == null ? '' : 'İngilizce tanımı: ${best?.gloss ?? info.senses.first.gloss}\n'}'
              '${_trMain == null ? '' : 'Türkçe karşılıkları: $_trMain\n'}'
              '${ctx == null ? '' : 'Okuduğu cümle: "${ctx.sentence}"'}',
        ),
      );
    }
    if (info.isEmpty && own.isEmpty && (ctx?.matches.isEmpty ?? true)) {
      children.add(Padding(padding: const EdgeInsets.all(16), child: Text(L('Bu kelime sözlükte bulunamadı.', 'This word was not found in the dictionary.'))));
    }

    return ListView(controller: widget.scroll, padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: children);
  }
}

/// "Word Family" tab: root, verb / noun / adjective / adverb forms, negative
/// forms, Turkish meanings and what each affix does. Comes from the bundled
/// dictionary; with an AI service it can be completed online (saved on device).
class WordFamilyView extends StatefulWidget {
  final AppState app;
  final String lemma;
  const WordFamilyView({super.key, required this.app, required this.lemma});

  @override
  State<WordFamilyView> createState() => _WordFamilyViewState();
}

class _WordFamilyViewState extends State<WordFamilyView> {
  WordFamily? offline;
  WordFamily? ai;
  bool builtIn = false;
  bool loading = false;
  String? error;

  @override
  void initState() {
    super.initState();
    offline = offlineFamily(widget.app.dict, widget.lemma);
    // Saved AI answer, then the built-in library; the AI is only asked on request.
    final cached = widget.app.user.familyAi(widget.lemma);
    final bundled = cached == null ? widget.app.dict.familyDetail(widget.lemma) : null;
    if (cached != null) {
      ai = WordFamily.fromJsonString(cached, fromAi: true);
    } else if (bundled != null) {
      ai = WordFamily.fromJsonString(bundled, fromAi: true);
      builtIn = true;
    }
  }

  Future<void> _askAi() async {
    final svc = AiService.fromSettings(widget.app.user);
    if (svc == null) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final f = await svc.wordFamily(widget.lemma);
      widget.app.user.setFamilyAi(widget.lemma, f.toJsonString());
      if (mounted) {
        setState(() {
          ai = f;
          builtIn = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = L('Yapay zekâya ulaşılamadı: ${errorText(e)}', 'Could not reach the AI: ${errorText(e)}'));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = ai ?? offline;
    final hasAi = AiService.fromSettings(widget.app.user) != null;
    final out = <Widget>[];
    if (f == null) {
      out.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            loading
                ? L('Kelime ailesi hazırlanıyor…', 'Preparing the word family…')
                : hasAi
                ? L('Sözlükte bu kelimenin ailesi yok.', 'The dictionary has no family for this word.')
                : L(
                    'Sözlükte bu kelimenin ailesi yok. Ayarlar\'dan bir yapay zekâ servisi bağlarsan oluşturabilirim.',
                    'The dictionary has no family for this word. Connect an AI service in Settings and I can build one.',
                  ),
          ),
        ),
      );
    } else {
      out.add(
        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: theme.colorScheme.primaryContainer.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(10)),
          child: Row(
            children: [
              Text(L('Temel kelime', 'Base word'), style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
              const SizedBox(width: 12),
              Text(f.root, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              if (f.rootTr != null && f.rootTr!.isNotEmpty && widget.app.showTr) ...[const SizedBox(width: 8), Flexible(child: Text('(${f.rootTr})', style: theme.textTheme.titleMedium))],
            ],
          ),
        ),
      );
      final groups = [('v', L('Fiil (Verb)', 'Verb')), ('n', L('İsim (Noun)', 'Noun')), ('a', L('Sıfat (Adjective)', 'Adjective')), ('r', L('Zarf (Adverb)', 'Adverb'))];
      for (final (pos, title) in groups) {
        final items = f.byPos(pos);
        if (items.isEmpty) continue;
        out.add(_familyGroup(theme, title, items));
      }
      if (f.negatives.isNotEmpty) out.add(_familyGroup(theme, L('Olumsuz / zıt halleri', 'Negative / opposite forms'), f.negatives, negative: true));
    }
    if (loading && f != null) {
      out.add(const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()));
    }
    if (error != null)
      out.add(
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(error!, style: TextStyle(color: theme.colorScheme.error)),
        ),
      );
    if (hasAi && ai == null && !loading && offline != null) {
      out.add(
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: OutlinedButton.icon(onPressed: _askAi, icon: const Icon(Icons.auto_awesome), label: Text(L('Yapay zekâ ile ayrıntılı göster', 'Show details with AI'))),
        ),
      );
    }
    if (f != null) {
      out.add(
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            builtIn
                ? L('Kaynak: dahili sözlük', 'Source: built-in dictionary')
                : f.fromAi
                ? L('Kaynak: yapay zekâ (cihaza kaydedildi)', 'Source: AI (saved on device)')
                : L('Kaynak: WordNet türetme bağlantıları', 'Source: WordNet derivation links'),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
          ),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }

  Widget _familyGroup(ThemeData theme, String title, List<FamilyEntry> items, {bool negative = false}) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.labelLarge?.copyWith(color: negative ? theme.colorScheme.error : theme.colorScheme.primary)),
          const SizedBox(height: 4),
          for (final e in items) _familyEntry(theme, e, negative),
        ],
      ),
    );
  }

  Widget _familyEntry(ThemeData theme, FamilyEntry e0, bool negative) {
    var e = e0;
    // An AI family without a sentence borrows one from the library, only if
    // it really uses the word as this part of speech (the offline family
    // already picked its own the same way).
    if (e.exEn == null && ai != null) {
      final (en, tr) = familyExample(widget.app.dict, e.word, e.pos);
      if (en != null) {
        e = FamilyEntry(e.word, e.pos, tr: e.tr, affixNote: e.affixNote, affixNoteEn: e.affixNoteEn, negative: e.negative, exEn: en, exTr: tr);
      }
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: negative ? theme.colorScheme.error : theme.colorScheme.primary, width: 3)),
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: e.word,
                  style: enStyle(
                    theme,
                    TextStyle(fontWeight: FontWeight.w700, fontSize: 16, decoration: e.word == widget.lemma ? TextDecoration.underline : null),
                  ).copyWith(fontWeight: FontWeight.w700),
                ),
                if (e.tr != null && e.tr!.isNotEmpty && widget.app.showTr) TextSpan(text: '  ${e.tr}', style: trStyle(theme)),
              ],
            ),
          ),
          if (e.note != null) Text(e.note!, style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
          if (e.exEn != null && (widget.app.showEn || widget.app.showTr)) ...[
            const SizedBox(height: 4),
            TapText('“${e.exEn}”', style: enStyle(theme, const TextStyle(fontStyle: FontStyle.italic, fontSize: 14), false)),
            if (e.exTr != null && widget.app.showTr)
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Text(e.exTr!, style: trStyle(theme, const TextStyle(fontSize: 14), false)),
              ),
          ],
        ],
      ),
    );
  }
}

class StatusButtons extends StatelessWidget {
  final WordStatus status;
  final ValueChanged<WordStatus> onChanged;
  const StatusButtons({super.key, required this.status, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<WordStatus>(
      segments: [
        ButtonSegment(value: WordStatus.learning, label: Text(L('Öğreneceğim', 'To learn')), icon: Icon(Icons.bookmark_add_outlined)),
        ButtonSegment(value: WordStatus.learned, label: Text(L('Öğrendim', 'Learned')), icon: Icon(Icons.check_circle_outline)),
      ],
      emptySelectionAllowed: true,
      selected: status == WordStatus.none ? {} : {status},
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) {
          if (!s.contains(WidgetState.selected)) return null;
          return status == WordStatus.learning ? learningColor.withValues(alpha: 0.35) : learnedColor.withValues(alpha: 0.35);
        }),
      ),
      onSelectionChanged: (s) => onChanged(s.isEmpty ? WordStatus.none : s.first),
    );
  }
}

class LangToggles extends StatelessWidget {
  final AppState app;
  final VoidCallback onChanged;
  const LangToggles({super.key, required this.app, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      children: [
        FilterChip(
          label: const Text('Türkçe'),
          selected: app.showTr,
          onSelected: (v) {
            app.setLang(tr: v);
            onChanged();
          },
        ),
        FilterChip(
          label: const Text('English'),
          selected: app.showEn,
          onSelected: (v) {
            app.setLang(en: v);
            onChanged();
          },
        ),
      ],
    );
  }
}

class ExprCard extends StatefulWidget {
  final AppState app;
  final Expr expr;
  final VoidCallback onChanged;
  final WordContext? ctx;
  const ExprCard({super.key, required this.app, required this.expr, required this.onChanged, this.ctx});

  @override
  State<ExprCard> createState() => _ExprCardState();
}

class _ExprCardState extends State<ExprCard> {
  bool translating = false;

  AppState get app => widget.app;
  Expr get expr => widget.expr;

  late final String? _gloss = expr.trShown == null ? wordGloss(app.dict, expr.phrase) : null;

  /// Task 5I: found in the sentence, but the context engine reads its words
  /// one by one here ("hot air rises"). The card stays (the learner keeps
  /// every meaning of the expression) with a calm note above the meaning, so
  /// the meaning does not read as the one in this sentence.
  /// Switch for the note (one line to roll back).
  static const showMaybeNotHere = true;
  late final bool _maybeNotHere =
      showMaybeNotHere && widget.ctx != null && ContextSenseCard.resolveExpr(app, widget.ctx!, expr)?.literalPhrase != null;

  /// An example with its Turkish when one is known: the built-in sense
  /// examples first, then a translated Tatoeba sentence, then the list's own
  /// English example.
  late final (String, String?)? _example = () {
    final key = '${expr.phrase}|${expr.cat}';
    final cached = app.user.exprDetail(key) ?? app.dict.exprDetail(expr.phrase, expr.cat);
    if (cached != null) {
      try {
        for (final s in jsonDecode(cached) as List) {
          for (final e in ((s as Map)['examples'] as List? ?? const [])) {
            final en = '${(e as Map)['en'] ?? ''}', tr = '${e['tr'] ?? ''}';
            if (en.isNotEmpty && tr.isNotEmpty) return (en, tr);
          }
        }
      } catch (_) {}
    }
    if (expr.ex != null && expr.exTr != null) return (expr.ex!, expr.exTr);
    // A one-word discourse marker ("well", "right") only with an example of
    // that use: opening the sentence, before a comma ("Well, ..."), not
    // "I did well".
    final single = !expr.phrase.contains(' ');
    final opener = RegExp('^\\W*${RegExp.escape(expr.phrase)},', caseSensitive: false);
    final t = app.dict.examples(key, limit: single && expr.cat == 'discourse_markers' ? 12 : 1);
    final fit = single && expr.cat == 'discourse_markers' ? t.where((x) => opener.hasMatch(x.$1)).toList() : t;
    if (fit.isNotEmpty) return (fit.first.$1, fit.first.$2);
    if (single && expr.cat == 'discourse_markers') return null;
    // An English-only example only when English is shown.
    return expr.ex == null || !app.showEn ? null : (expr.ex!, null);
  }();

  /// Entries with only an English definition can be translated on request when
  /// an AI service is connected; the result is saved on the device. Nothing is
  /// fetched automatically, so the panel never waits for the internet.
  Future<void> _translateIfNeeded() async {
    if (!expr.needsAi) return;
    final svc = AiService.fromSettings(app.user);
    if (svc == null) return;
    setState(() => translating = true);
    try {
      await app.analyzer.translateExprsNow(svc, [expr]);
    } catch (_) {
      // Offline or service error: the English definition stays visible.
    } finally {
      if (mounted) setState(() => translating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = categoryById[expr.cat]!;
    final theme = Theme.of(context);
    final tr = expr.trShown;
    // A one-word entry's English comes from the word's first dictionary
    // sense ("well": "in a good manner"), not from this use, so it is left
    // out when the Turkish is known. Without Turkish it is always shown.
    final single = !expr.phrase.contains(' ');
    final showEn = (app.showEn && !(single && tr != null)) || tr == null;
    final st = app.user.statuses[expr.phrase] ?? WordStatus.none;
    final dark = theme.brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
      decoration: BoxDecoration(
        color: Color.alphaBlend(c.color.withValues(alpha: dark ? 0.10 : 0.07), dark ? const Color(0x0EFFECCD) : theme.colorScheme.surfaceContainerLowest),
        borderRadius: BorderRadius.circular(18),
        border: Border(left: BorderSide(color: c.color, width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  displayPhrase(expr.phrase),
                  style: TextStyle(fontFamily: readingFont, fontWeight: FontWeight.w700, fontSize: 18, color: theme.colorScheme.onSurface),
                ),
              ),
              const SizedBox(width: 8),
              // Task 5L: may wrap ("Prepositional phrases" overflowed a 320 px phone).
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    uiEnglish || (app.showEn && !app.showTr) ? c.name : c.tr,
                    textAlign: TextAlign.end,
                    style: TextStyle(color: c.color, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
          if (_maybeNotHere)
            Padding(
              key: const ValueKey('expr-card-maybe-not-here'),
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(Icons.info_outline, size: 16, color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      L('Bu cümlede kalıp olarak kullanılmamış olabilir; kelimeler düz anlamında görünüyor. Kalıp olarak anlamı:',
                          'It may not be used as an expression in this sentence; the words look literal. As an expression it means:'),
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          if (app.showTr && tr != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LangLine(
                en: false,
                child: Text(tr, style: panelTrStyle(theme, size: _maybeNotHere ? 15.5 : 17, weight: _maybeNotHere ? FontWeight.w600 : FontWeight.w700)),
              ),
            ),
          // No Turkish yet: at least the words one by one, never English alone.
          if (app.showTr && tr == null && _gloss != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LangLine(
                en: false,
                child: Text(L('Kelime kelime: $_gloss', 'Word by word: $_gloss'), style: panelTrStyle(theme, size: 14.5, weight: FontWeight.w500)),
              ),
            ),
          if (showEn && expr.en != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LangLine(en: true, child: TapText(expr.en!, style: panelEnStyle(theme, size: 13.5))),
            ),
          if (app.showTr && expr.aiExp != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(expr.aiExp!, style: panelTrStyle(theme, size: 14, weight: FontWeight.w500)),
            ),
          if (translating)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 8),
                  Text(L('Türkçeye çevriliyor…', 'Translating into Turkish…'), style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          if (_example case final ex?)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.only(left: 10),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: goldSoft(theme), width: 3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TapText(ex.$1, style: panelEnStyle(theme, size: 14)),
                  if (app.showTr && ex.$2 != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(ex.$2!, style: panelTrStyle(theme, size: 14, weight: FontWeight.w500)),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusButtons(
                status: st,
                onChanged: (s) {
                  app.setWord(expr.phrase, s, meaning: expr.tr);
                  widget.onChanged();
                },
              ),
              if (expr.needsAi && !translating && AiService.fromSettings(app.user) != null)
                TextButton.icon(onPressed: _translateIfNeeded, icon: const Icon(Icons.auto_awesome, size: 18), label: Text(L('Türkçeye çevir', 'Translate to Turkish'))),
              if (widget.ctx != null && expr.pattern.length > 1)
                TextButton.icon(
                  onPressed: () => showExprSheet(context, app, expr, widget.ctx!, expr.phrase.split(' ')),
                  icon: const Icon(Icons.menu_book_outlined, size: 18),
                  label: Text(L('Anlamlar ve örnekler', 'Meanings and examples')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class SentenceText extends StatelessWidget {
  final String sentence;
  final String? word;
  final Set<String>? highlight;
  final bool lockHighlight;
  const SentenceText(this.sentence, this.word, {this.highlight, this.lockHighlight = false});

  @override
  Widget build(BuildContext context) => TapText(sentence, style: const TextStyle(fontSize: 16, height: 1.45), highlight: highlight ?? {word!.toLowerCase()}, lockHighlight: lockHighlight);
}

/// "V1 find · V2 found · V3 found" under an irregular verb's header, with the
/// form the learner tapped in bold. "be" has two V2 forms (was / were).
class VerbFormsRow extends StatelessWidget {
  final List<String> forms; // V1, V2..., V3
  final String tapped;
  const VerbFormsRow({super.key, required this.forms, required this.tapped});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = enStyle(theme, theme.textTheme.titleMedium);
    final groups = [
      ('V1', [forms.first]),
      ('V2', forms.sublist(1, forms.length - 1)),
      ('V3', [forms.last]),
    ];
    final spans = <InlineSpan>[];
    for (final (label, words) in groups) {
      if (spans.isNotEmpty) spans.add(const TextSpan(text: '    '));
      spans.add(
        TextSpan(
          text: '$label ',
          style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700),
        ),
      );
      for (var i = 0; i < words.length; i++) {
        if (i > 0)
          spans.add(
            TextSpan(
              text: ' / ',
              style: base.copyWith(color: theme.hintColor),
            ),
          );
        final on = words[i] == tapped;
        spans.add(
          TextSpan(
            text: words[i],
            style: on ? base.copyWith(fontWeight: FontWeight.w800, color: theme.colorScheme.onSurface) : base.copyWith(fontWeight: FontWeight.w400, color: theme.colorScheme.onSurfaceVariant),
          ),
        );
      }
    }
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: Text.rich(TextSpan(children: spans), key: const ValueKey('verb-forms')),
    );
  }
}
