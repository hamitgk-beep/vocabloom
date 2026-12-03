import 'dart:math';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data/user_db.dart';
import '../l10n.dart';
import '../nlp/word_roots.dart';
import 'meaning_parts.dart';
import 'panel.dart';
import 'theme.dart';
import 'word_sheet.dart';

/// A word written in its parts, the root in gold: con·tra·DICT.
class RootSplit extends StatelessWidget {
  final RootWord word;
  final double size;
  const RootSplit(this.word, {super.key, this.size = 17});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final spans = <TextSpan>[];
    for (var i = 0; i < word.parts.length; i++) {
      final p = word.parts[i];
      if (i > 0) spans.add(TextSpan(text: '·', style: TextStyle(color: cs.outline, fontWeight: FontWeight.w400)));
      spans.add(TextSpan(
        text: p.text,
        style: p.isRoot
            ? TextStyle(color: cs.primary, fontWeight: FontWeight.w800)
            : TextStyle(color: p.meaning == null ? cs.onSurfaceVariant : cs.onSurface, fontWeight: FontWeight.w600),
      ));
    }
    return Text.rich(TextSpan(children: spans), style: TextStyle(fontFamily: readingFont, fontSize: size, height: 1.25));
  }
}

/// "pre = önce  +  dict = söylemek".
class RootParts extends StatelessWidget {
  final RootWord word;
  const RootParts(this.word, {super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final parts = word.explained;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0) Text('+', style: TextStyle(color: cs.outline, fontWeight: FontWeight.w600)),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: parts[i].text, style: TextStyle(fontWeight: FontWeight.w700, color: parts[i].isRoot ? cs.primary : cs.onSurface)),
              TextSpan(text: ' = ${parts[i].meaning}', style: TextStyle(color: cs.onSurfaceVariant)),
            ]),
            style: t.textTheme.bodyMedium,
          ),
        ],
      ],
    );
  }
}

/// The root's mark: its forms in a small gold-tinted box.
class _RootBadge extends StatelessWidget {
  final WordRoot root;
  final double size;
  const _RootBadge(this.root, {this.size = 52});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: goldSoft(t), borderRadius: BorderRadius.circular(size * 0.3)),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(root.forms.first,
            style: TextStyle(fontFamily: readingFont, fontWeight: FontWeight.w700, fontSize: size * 0.36, color: t.colorScheme.primary)),
      ),
    );
  }
}

/// Short Turkish of a word for lists and the practice: at most two meanings.
String? rootWordMeaning(AppState app, String word) {
  final m = app.shortMeaning(word);
  if (m == null) return null;
  final bits = m.split(RegExp(r'\s*[,;]\s*')).where((s) => s.isNotEmpty).take(2);
  return bits.join(', ');
}

// ----------------------------------------------------------------- word panel

/// The "Root" card of the word panel: the word in its parts, what each part
/// means and the other words on the same root. Nothing when the word is not
/// in the root list.
class WordRootCard extends StatefulWidget {
  final AppState app;
  final String lemma;
  const WordRootCard({super.key, required this.app, required this.lemma});

  @override
  State<WordRootCard> createState() => _WordRootCardState();
}

class _WordRootCardState extends State<WordRootCard> {
  WordRoots? roots = WordRoots.loaded;

  @override
  void initState() {
    super.initState();
    if (roots == null) {
      WordRoots.load().then((r) {
        if (mounted) setState(() => roots = r);
      }, onError: (_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = roots?.of(widget.lemma) ?? const [];
    if (found.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Column(
      key: const ValueKey('word-root'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PanelHeading(L('KÖKÜ', 'ROOT')),
        for (final (root, word) in found)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PanelCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                RootSplit(word, size: 22),
                const SizedBox(height: 6),
                RootParts(word),
                const SizedBox(height: 10),
                Text(
                  L('${root.forms.first} ile kurulan diğer kelimeler', 'Other words built on ${root.forms.first}'),
                  style: t.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final w in root.words.where((w) => w.word != word.word).take(5))
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(w.word, style: enStyle(t, t.textTheme.bodyMedium)),
                      onPressed: () => showWordSheet(context, widget.app, w.word, lemma: w.word),
                    ),
                  ActionChip(
                    key: ValueKey('root-open-${root.id}'),
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(Icons.spa_outlined, size: 16, color: cs.primary),
                    label: Text(L('Tüm aile (${root.words.length})', 'Whole family (${root.words.length})')),
                    onPressed: () => openRoot(context, widget.app, root),
                  ),
                ]),
              ]),
            ),
          ),
      ],
    );
  }
}

Future<void> openRoot(BuildContext context, AppState app, WordRoot root) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => RootDetailPage(app: app, root: root)));

// ----------------------------------------------------------------- root list

/// "Word roots" in the Dictionary tab: every root, searchable by the root,
/// its meaning or a word built on it.
class RootsPage extends StatefulWidget {
  final AppState app;
  const RootsPage({super.key, required this.app});

  @override
  State<RootsPage> createState() => _RootsPageState();
}

class _RootsPageState extends State<RootsPage> {
  WordRoots? roots = WordRoots.loaded;
  String q = '';

  @override
  void initState() {
    super.initState();
    if (roots == null) WordRoots.load().then((r) => mounted ? setState(() => roots = r) : null);
  }

  bool _match(WordRoot r) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return true;
    return r.forms.any((f) => f.startsWith(s)) ||
        r.tr.toLowerCase().contains(s) ||
        r.en.toLowerCase().contains(s) ||
        r.words.any((w) => w.word.startsWith(s));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final list = roots?.roots.where(_match).toList();
    final words = roots?.roots.fold<int>(0, (n, r) => n + r.words.length) ?? 0;
    return Scaffold(
      appBar: AppBar(title: Text(L('Kelime kökleri', 'Word roots'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: list == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
                  Text(
                    L('İngilizcedeki pek çok kelime Latince ve Yunanca köklerden kurulur. Bir kökü öğrenince, onunla kurulan kelimeleri de tahmin edebilirsin. ${roots!.roots.length} kök, $words kelime.',
                        'Many English words are built from Latin and Greek roots. Learn one root and you can guess the words built on it. ${roots!.roots.length} roots, $words words.'),
                    style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant, height: 1.45),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('roots-search'),
                    autocorrect: false,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: L('Kök, anlam ya da kelime ara', 'Search a root, a meaning or a word'),
                    ),
                    onChanged: (v) => setState(() => q = v),
                  ),
                  const SizedBox(height: 8),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(L('Bu aramayla eşleşen kök yok.', 'No root matches this search.'), style: t.textTheme.bodyMedium),
                    ),
                  for (final r in list) _rootTile(t, r),
                  const SizedBox(height: 16),
                  Text(
                    L('Kök listesi bu uygulama için yapay zekâ desteğiyle hazırlandı ve henüz elle kontrol edilmedi (CC BY-SA 4.0). Kelimelerin Türkçe anlamları sözlükten gelir.',
                        'The root list was written for this app with AI help and has not been checked by hand yet (CC BY-SA 4.0). The Turkish meanings of the words come from the dictionary.'),
                    style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
                  ),
                ]),
        ),
      ),
    );
  }

  Widget _rootTile(ThemeData t, WordRoot r) {
    final cs = t.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: cs.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: cs.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('root-${r.id}'),
          onTap: () => openRoot(context, widget.app, r),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
            child: Row(children: [
              _RootBadge(r),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: r.label, style: TextStyle(fontFamily: readingFont, fontWeight: FontWeight.w700, color: cs.primary)),
                      TextSpan(text: '  ${r.meaning}', style: TextStyle(fontWeight: FontWeight.w600, color: cs.onSurface)),
                    ]),
                    style: t.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    r.words.take(4).map((w) => w.word).join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: enStyle(t, t.textTheme.bodyMedium, false),
                  ),
                  const SizedBox(height: 2),
                  Text(L('${r.origin} · ${r.words.length} kelime', '${r.origin} · ${r.words.length} words'),
                      style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- one root

/// One root: what it means and every word built on it, with their parts and
/// Turkish. From here the words go to My Words, or into a short practice.
class RootDetailPage extends StatefulWidget {
  final AppState app;
  final WordRoot root;
  const RootDetailPage({super.key, required this.app, required this.root});

  @override
  State<RootDetailPage> createState() => _RootDetailPageState();
}

class _RootDetailPageState extends State<RootDetailPage> {
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final r = widget.root;
    final app = widget.app;
    final notSaved = [for (final w in r.words) if (app.user.statuses[w.word] == null) w.word];
    return Scaffold(
      appBar: AppBar(title: Text(L('Kök: ${r.forms.first}', 'Root: ${r.forms.first}'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
            // Head: the root big, its meaning and where it comes from.
            Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              decoration: BoxDecoration(color: goldSoft(t), borderRadius: BorderRadius.circular(22)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.spa_outlined, size: 18, color: cs.primary),
                  const SizedBox(width: 6),
                  Text(upperUi(r.origin), style: t.textTheme.labelMedium?.copyWith(letterSpacing: 1.0, color: cs.primary, fontWeight: FontWeight.w700)),
                ]),
                const SizedBox(height: 8),
                Text(r.label, style: TextStyle(fontFamily: readingFont, fontSize: 34, fontWeight: FontWeight.w700, height: 1.1, color: cs.primary)),
                const SizedBox(height: 4),
                Text(r.meaning, style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: cs.onSurface)),
                const SizedBox(height: 6),
                Text(
                  L('Bu kökle kurulan ${r.words.length} kelime. Her kelimede kökün yanındaki ekler anlamı nasıl değiştiriyor, ona bak.',
                      '${r.words.length} words built on this root. See how the parts around the root change the meaning.'),
                  style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
                ),
                const SizedBox(height: 14),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  GoldButton(
                    key: const ValueKey('root-practice'),
                    icon: Icons.psychology_alt_outlined,
                    label: L('Alıştırma yap', 'Practise'),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RootPracticePage(app: app, root: r))),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('root-save-all'),
                    icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                    label: Text(notSaved.isEmpty ? L('Hepsi kelimelerimde', 'All in My Words') : L('Kelimelerime ekle (${notSaved.length})', 'Add to My Words (${notSaved.length})')),
                    onPressed: notSaved.isEmpty
                        ? null
                        : () {
                            for (final w in notSaved) {
                              app.setWord(w, WordStatus.learning, meaning: app.shortMeaning(w));
                            }
                            setState(() {});
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(L('${notSaved.length} kelime tekrar listene eklendi.', '${notSaved.length} words added to your review list.')),
                            ));
                          },
                  ),
                ]),
              ]),
            ),
            SectionLabel(L('Kelime ailesi', 'Word family')),
            for (final w in r.words) _wordRow(t, w),
          ]),
        ),
      ),
    );
  }

  Widget _wordRow(ThemeData t, RootWord w) {
    final cs = t.colorScheme;
    final m = rootWordMeaning(widget.app, w.word);
    final st = widget.app.user.statuses[w.word];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: cs.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: cs.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            await showWordSheet(context, widget.app, w.word, lemma: w.word);
            if (mounted) setState(() {});
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  RootSplit(w, size: 19),
                  if (m != null) ...[
                    const SizedBox(height: 2),
                    Text(m, style: trStyle(t, t.textTheme.bodyLarge)),
                  ],
                  const SizedBox(height: 4),
                  DefaultTextStyle.merge(style: t.textTheme.bodySmall, child: RootParts(w)),
                ]),
              ),
              if (st != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 6),
                  child: Icon(Icons.circle, size: 12, color: st == WordStatus.learning ? learningColor : learnedColor),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- practice

/// One question: the word in its parts, four Turkish meanings.
class RootQuestion {
  final RootWord word;
  final String answer;
  final List<String> options;
  const RootQuestion(this.word, this.answer, this.options);
}

/// Questions for a root: each word whose Turkish is known, asked once, with
/// three wrong meanings from the same root first, then from other roots.
List<RootQuestion> rootQuestions(WordRoot root, List<WordRoot> all, String? Function(String) meaning, {Random? rnd, int max = 8}) {
  rnd ??= Random();
  final known = <RootWord, String>{};
  for (final w in root.words) {
    final m = meaning(w.word);
    if (m != null && m.isNotEmpty) known[w] = m;
  }
  final others = <String>[
    for (final r in all)
      if (r != root)
        for (final w in r.words.take(3)) ?meaning(w.word),
  ]..shuffle(rnd);
  final words = known.keys.toList()..shuffle(rnd);
  final out = <RootQuestion>[];
  for (final w in words.take(max)) {
    final answer = known[w]!;
    final wrong = <String>{};
    for (final m in [...(known.values.toList()..shuffle(rnd)), ...others]) {
      if (wrong.length == 3) break;
      if (m != answer) wrong.add(m);
    }
    out.add(RootQuestion(w, answer, [answer, ...wrong]..shuffle(rnd)));
  }
  return out;
}

/// "Guess from the root": the word in its parts and what the parts mean;
/// pick its Turkish. Missed words can go to My Words for review.
class RootPracticePage extends StatefulWidget {
  final AppState app;
  final WordRoot root;
  final Random? rnd;
  const RootPracticePage({super.key, required this.app, required this.root, this.rnd});

  @override
  State<RootPracticePage> createState() => _RootPracticePageState();
}

class _RootPracticePageState extends State<RootPracticePage> {
  late List<RootQuestion> qs = rootQuestions(
    widget.root,
    WordRoots.loaded?.roots ?? [widget.root],
    (w) => rootWordMeaning(widget.app, w),
    rnd: widget.rnd,
  );
  int at = 0;
  String? picked;
  final missed = <String>[];
  int right = 0;
  bool saved = false;

  void _pick(String o) {
    if (picked != null) return;
    setState(() {
      picked = o;
      if (o == qs[at].answer) {
        right++;
      } else {
        missed.add(qs[at].word.word);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final done = at >= qs.length;
    return Scaffold(
      appBar: AppBar(title: Text(L('Kökten tahmin et: ${widget.root.forms.first}', 'Guess from the root: ${widget.root.forms.first}'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: done ? _result(t) : _question(t, cs)),
        ),
      ),
    );
  }

  List<Widget> _question(ThemeData t, ColorScheme cs) {
    final q = qs[at];
    return [
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(value: (at + (picked == null ? 0 : 1)) / qs.length, minHeight: 6),
      ),
      const SizedBox(height: 6),
      Text(L('Soru ${at + 1} / ${qs.length}', 'Question ${at + 1} of ${qs.length}'), style: t.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
      const SizedBox(height: 14),
      PanelCard(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          RootSplit(q.word, size: 30),
          const SizedBox(height: 10),
          RootParts(q.word),
        ]),
      ),
      const SizedBox(height: 16),
      Text(L('Parçalara bakarak tahmin et: bu kelime ne demek?', 'Use the parts to guess: what does this word mean?'), style: t.textTheme.titleSmall),
      const SizedBox(height: 10),
      for (final o in q.options) _option(t, cs, q, o),
      if (picked != null) ...[
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: GoldButton(
            key: const ValueKey('root-next'),
            label: at + 1 < qs.length ? L('Sonraki', 'Next') : L('Sonucu gör', 'See the result'),
            icon: Icons.arrow_forward_rounded,
            trailingIcon: true,
            onPressed: () => setState(() {
              at++;
              picked = null;
            }),
          ),
        ),
      ],
    ];
  }

  Widget _option(ThemeData t, ColorScheme cs, RootQuestion q, String o) {
    final isAnswer = o == q.answer;
    final show = picked != null;
    final good = show && isAnswer;
    final bad = show && o == picked && !isAnswer;
    final color = good ? learnedColor : (bad ? cs.error : cs.outlineVariant);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: good ? learnedColor.withValues(alpha: 0.12) : (bad ? cs.error.withValues(alpha: 0.10) : cs.surface),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: color, width: show && (good || bad) ? 2 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _pick(o),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Expanded(child: Text(o, style: trStyle(t, t.textTheme.bodyLarge))),
                if (good) Icon(Icons.check_circle_rounded, color: learnedColor),
                if (bad) Icon(Icons.cancel_rounded, color: cs.error),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _result(ThemeData t) {
    final cs = t.colorScheme;
    final app = widget.app;
    return [
      const SizedBox(height: 12),
      Center(child: _RootBadge(widget.root, size: 72)),
      const SizedBox(height: 14),
      Center(
        child: Text(L('${qs.length} sorudan $right doğru', '$right of ${qs.length} correct'),
            style: t.textTheme.headlineSmall, textAlign: TextAlign.center),
      ),
      const SizedBox(height: 6),
      Center(
        child: Text(
          missed.isEmpty
              ? L('Hepsini kökten çözdün.', 'You worked them all out from the root.')
              : L('Kaçırdıkların: ${missed.join(', ')}', 'Missed: ${missed.join(', ')}'),
          textAlign: TextAlign.center,
          style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
        ),
      ),
      const SizedBox(height: 18),
      if (missed.isNotEmpty)
        Center(
          child: OutlinedButton.icon(
            key: const ValueKey('root-save-missed'),
            icon: Icon(saved ? Icons.check_rounded : Icons.bookmark_add_outlined, size: 18),
            label: Text(saved ? L('Tekrar listene eklendi', 'Added to your review list') : L('Kaçırdıklarımı tekrar listeme ekle', 'Add the missed words to my review list')),
            onPressed: saved
                ? null
                : () {
                    for (final w in missed) {
                      if (app.user.statuses[w] == null) app.setWord(w, WordStatus.learning, meaning: app.shortMeaning(w));
                    }
                    setState(() => saved = true);
                  },
          ),
        ),
      const SizedBox(height: 10),
      Center(
        child: TextButton.icon(
          icon: const Icon(Icons.refresh_rounded),
          label: Text(L('Yeniden dene', 'Try again')),
          onPressed: () => setState(() {
            qs = rootQuestions(widget.root, WordRoots.loaded?.roots ?? [widget.root], (w) => rootWordMeaning(app, w), rnd: widget.rnd);
            at = 0;
            picked = null;
            right = 0;
            missed.clear();
            saved = false;
          }),
        ),
      ),
    ];
  }
}
