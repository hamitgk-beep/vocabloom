import 'dart:math';
import '../ads/ads.dart';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data/user_db.dart';
import '../l10n.dart';
import '../nlp/word_roots.dart';
import 'meaning_parts.dart';
import 'panel.dart';
import 'theme.dart';
import 'word_sheet.dart';

// Storilex's word-building colours: prefixes teal, roots gold, suffixes rose.
// Each pair keeps 4.5:1 on the cream card by day and on the brown card by night.
Color prefixColor(ThemeData t) => t.brightness == Brightness.dark ? const Color(0xFF6FD3C4) : const Color(0xFF0F766E);
Color rootColor(ThemeData t) => t.colorScheme.primary;
Color suffixColor(ThemeData t) => t.brightness == Brightness.dark ? const Color(0xFFF2A0B8) : const Color(0xFFA3264D);

Color kindColor(ThemeData t, RootKind k) => switch (k) {
      RootKind.prefix => prefixColor(t),
      RootKind.suffix => suffixColor(t),
      RootKind.root => rootColor(t),
    };

/// The colour of one part of a split word: the root gold; a part before it
/// teal, after it rose. For an affix word the affix takes its own colour.
Color _partColor(ThemeData t, RootWord w, int i, RootKind kind) {
  final p = w.parts[i];
  if (p.isRoot) return kindColor(t, kind);
  if (p.base != null) return t.colorScheme.onSurface;
  if (p.otherRoot) return rootColor(t);
  if (p.meaning == null) return t.colorScheme.onSurfaceVariant;
  return prefixColor(t);
}

/// A word written in its parts, each part in its colour: con·tra·DICT.
class RootSplit extends StatelessWidget {
  final RootWord word;
  final double size;
  final RootKind kind;
  const RootSplit(this.word, {super.key, this.size = 17, this.kind = RootKind.root});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final spans = <TextSpan>[];
    for (var i = 0; i < word.parts.length; i++) {
      final p = word.parts[i];
      if (i > 0) spans.add(TextSpan(text: '·', style: TextStyle(color: t.colorScheme.outline, fontWeight: FontWeight.w400)));
      spans.add(TextSpan(
        text: p.text,
        style: TextStyle(color: _partColor(t, word, i, kind), fontWeight: p.isRoot ? FontWeight.w800 : FontWeight.w600),
      ));
    }
    return Text.rich(TextSpan(children: spans), style: TextStyle(fontFamily: readingFont, fontSize: size, height: 1.25));
  }
}

/// "pre = önce  +  dict = söylemek" (a base word's Turkish from the dictionary).
class RootParts extends StatelessWidget {
  final RootWord word;
  final AppState? app;
  final RootKind kind;
  const RootParts(this.word, {super.key, this.app, this.kind = RootKind.root});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final parts = [
      for (var i = 0; i < word.parts.length; i++)
        if (word.parts[i].meaning != null || word.parts[i].base != null) i,
    ];
    String? meaningOf(RootPart p) => p.meaning ?? (p.base == null || app == null ? null : rootWordMeaning(app!, p.base!, max: 1));
    String textOf(RootPart p) => p.base != null ? p.base! : (p.isRoot && kind == RootKind.suffix ? '-${p.text}' : p.isRoot && kind == RootKind.prefix ? '${p.text}-' : p.text);
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var j = 0; j < parts.length; j++) ...[
          if (j > 0) Text('+', style: TextStyle(color: cs.outline, fontWeight: FontWeight.w700)),
          Text.rich(
            TextSpan(children: [
              TextSpan(
                text: textOf(word.parts[parts[j]]),
                style: TextStyle(fontWeight: FontWeight.w700, color: _partColor(t, word, parts[j], kind)),
              ),
              if (meaningOf(word.parts[parts[j]]) case final m?) TextSpan(text: ' = $m', style: TextStyle(color: cs.onSurfaceVariant)),
            ]),
            style: t.textTheme.bodyMedium,
          ),
        ],
      ],
    );
  }
}

/// The root's mark in a tinted rounded square: "dict", "un-", "-er".
class RootBadge extends StatelessWidget {
  final WordRoot root;
  final double size;
  const RootBadge(this.root, {super.key, this.size = 52});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = kindColor(t, root.kind);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: t.brightness == Brightness.dark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(root.mark, style: TextStyle(fontFamily: readingFont, fontWeight: FontWeight.w700, fontSize: size * 0.36, color: c)),
      ),
    );
  }
}

/// Short Turkish of a word for lists and the practice: at most two meanings.
String? rootWordMeaning(AppState app, String word, {int max = 2}) {
  final m = app.shortMeaning(word);
  if (m == null) return null;
  final bits = m.split(RegExp(r'\s*[,;]\s*')).where((s) => s.isNotEmpty).take(max);
  return bits.join(', ');
}

/// Stars won on a root's practice (0–3), kept on the device.
int rootStars(AppState app, WordRoot r) => int.tryParse(app.user.getSetting('roots_stars_${r.kind.name}_${r.id}') ?? '') ?? 0;

void _saveStars(AppState app, WordRoot r, int stars) {
  if (stars > rootStars(app, r)) app.user.setSetting('roots_stars_${r.kind.name}_${r.id}', '$stars');
}

/// Stars for a score: all right 3, at least 70 % 2, at least 40 % 1.
int starsFor(int right, int total) {
  if (total == 0) return 0;
  final p = right / total;
  return p >= 1 ? 3 : (p >= 0.7 ? 2 : (p >= 0.4 ? 1 : 0));
}

class _Stars extends StatelessWidget {
  final int n;
  final double size;
  const _Stars(this.n, {this.size = 14});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Semantics(
      label: L('$n yıldız', '$n stars'),
      child: ExcludeSemantics(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 3; i++)
            Icon(i < n ? Icons.star_rounded : Icons.star_outline_rounded, size: size, color: i < n ? const Color(0xFFE0A526) : t.colorScheme.outlineVariant),
        ]),
      ),
    );
  }
}

// ----------------------------------------------------------------- word panel

/// The word panel's "Root" / "Affix" cards: the word in its parts, what each
/// part means and other words built the same way. Nothing when the word is
/// not in the lists.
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
    final hasRoot = found.any((f) => !f.$1.isAffix);
    final hasAffix = found.any((f) => f.$1.isAffix);
    return Column(
      key: const ValueKey('word-root'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PanelHeading(hasRoot && hasAffix ? L('KÖKÜ VE EKLERİ', 'ROOT AND AFFIXES') : (hasRoot ? L('KÖKÜ', 'ROOT') : L('EKİ', 'AFFIX'))),
        for (final (root, word) in found)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PanelCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: RootSplit(word, size: 22, kind: root.kind)),
                  _KindChip(root),
                ]),
                const SizedBox(height: 6),
                RootParts(word, app: widget.app, kind: root.kind),
                if (root.does != null) ...[
                  const SizedBox(height: 4),
                  Text(root.does!, style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant, height: 1.35)),
                ],
                const SizedBox(height: 10),
                Text(
                  // Every form of it, so "con·cern" does not read as if built with "cert".
                  root.forms.length > 1
                      ? L('Aynı ${_kindTr(root.kind)} (${root.label}) ile kurulan başka kelimeler', 'More words with the same ${_kindEn(root.kind)} (${root.label})')
                      : L('${root.mark} ile kurulan başka kelimeler', 'More words built with ${root.mark}'),
                  style: t.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final w in root.words.where((w) => w.word != word.word).take(5))
                    ActionChip(
                      label: Text(w.word, style: enStyle(t, t.textTheme.bodyMedium)),
                      onPressed: () => showWordSheet(context, widget.app, w.word, lemma: w.word),
                    ),
                  ActionChip(
                    key: ValueKey('root-open-${root.id}'),
                    avatar: Icon(Icons.spa_outlined, size: 16, color: kindColor(t, root.kind)),
                    label: Text(L('Tümü (${root.words.length})', 'All (${root.words.length})')),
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

String _kindTr(RootKind k) => switch (k) { RootKind.root => 'kök', RootKind.prefix => 'ön ek', RootKind.suffix => 'son ek' };
String _kindEn(RootKind k) => switch (k) { RootKind.root => 'root', RootKind.prefix => 'prefix', RootKind.suffix => 'suffix' };

class _KindChip extends StatelessWidget {
  final WordRoot root;
  const _KindChip(this.root);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = kindColor(t, root.kind);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(root.isAffix ? root.origin : L('Kök', 'Root'), style: t.textTheme.labelSmall?.copyWith(color: c, fontWeight: FontWeight.w700)),
    );
  }
}

Future<void> openRoot(BuildContext context, AppState app, WordRoot root) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => RootDetailPage(app: app, root: root)));

Future<void> openPractice(BuildContext context, AppState app, List<WordRoot> pool, {WordRoot? root}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => RootPracticePage(app: app, root: root, pool: pool)));

// ----------------------------------------------------------------- the hub

/// "Roots and affixes" in the Dictionary tab: the root of the day, then
/// every root, prefix and suffix, searchable, each with its stars.
class RootsPage extends StatefulWidget {
  final AppState app;

  /// For tests and screenshots: the day that picks the root of the day.
  final DateTime? today;
  const RootsPage({super.key, required this.app, this.today});

  @override
  State<RootsPage> createState() => _RootsPageState();
}

class _RootsPageState extends State<RootsPage> {
  WordRoots? roots = WordRoots.loaded;
  String q = '';
  RootKind tab = RootKind.root;

  @override
  void initState() {
    super.initState();
    if (roots == null) WordRoots.load().then((r) => mounted ? setState(() => roots = r) : null);
  }

  bool _match(WordRoot r) {
    final s = q.trim().toLowerCase().replaceAll('-', '');
    if (s.isEmpty) return true;
    return r.forms.any((f) => f.startsWith(s)) ||
        r.tr.toLowerCase().contains(s) ||
        r.en.toLowerCase().contains(s) ||
        r.words.any((w) => w.word.startsWith(s));
  }

  WordRoot _ofTheDay(WordRoots rs) {
    final d = widget.today ?? DateTime.now();
    final n = DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(2026)).inDays;
    return rs.roots[n % rs.roots.length];
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final rs = roots;
    return Scaffold(
      appBar: AppBar(title: Text(L('Kökler ve ekler', 'Roots and affixes'))),
      body: rs == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: CustomScrollView(slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    sliver: SliverList.list(children: [
                      if (q.isEmpty) _DayCard(app: widget.app, root: _ofTheDay(rs), all: rs),
                      if (q.isEmpty) const AdSlot(margin: EdgeInsets.only(top: 14)),
                      const SizedBox(height: 14),
                      _Legend(rs),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('roots-search'),
                        autocorrect: false,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search_rounded),
                          hintText: L('Kök, ek, anlam ya da kelime ara', 'Search a root, an affix, a meaning or a word'),
                        ),
                        onChanged: (v) => setState(() => q = v),
                      ),
                      const SizedBox(height: 12),
                      SegmentedButton<RootKind>(
                        key: const ValueKey('roots-tabs'),
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(value: RootKind.root, label: Text(L('Kökler', 'Roots'))),
                          ButtonSegment(value: RootKind.prefix, label: Text(L('Ön ekler', 'Prefixes'))),
                          ButtonSegment(value: RootKind.suffix, label: Text(L('Son ekler', 'Suffixes'))),
                        ],
                        selected: {tab},
                        onSelectionChanged: (s) => setState(() => tab = s.first),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        switch (tab) {
                          RootKind.root => L('Latince ve Yunanca kökler: bir kökü öğren, ailesindeki kelimeleri tahmin et.',
                              'Latin and Greek roots: learn one, then guess the words in its family.'),
                          RootKind.prefix => L('Kelimenin başına gelir ve anlamını ya da yönünü değiştirir: happy → unhappy.',
                              'Goes before a word and changes its meaning or direction: happy → unhappy.'),
                          RootKind.suffix => L('Kelimenin sonuna gelir ve türünü belirler: teach → teacher (yapan kişi).',
                              'Goes at the end and sets the word type: teach → teacher (the person who does it).'),
                        },
                        style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
                      ),
                    ]),
                  ),
                  _grid(t, rs.ofKind(tab).where(_match).toList()),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    sliver: SliverList.list(children: [
                      Center(
                        child: OutlinedButton.icon(
                          key: const ValueKey('roots-mixed'),
                          icon: const Icon(Icons.shuffle_rounded, size: 18),
                          label: Text(L('Karışık oyna: ${_tabName(tab)}', 'Mixed game: ${_tabName(tab)}')),
                          onPressed: () => openPractice(context, widget.app, rs.ofKind(tab)),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        L('Kelimelerin Türkçe anlamları sözlükten gelir.', 'The Turkish meanings of the words come from the dictionary.'),
                        style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
                      ),
                    ]),
                  ),
                ]),
              ),
            ),
    );
  }

  String _tabName(RootKind k) => switch (k) {
        RootKind.root => L('kökler', 'roots'),
        RootKind.prefix => L('ön ekler', 'prefixes'),
        RootKind.suffix => L('son ekler', 'suffixes'),
      };

  Widget _grid(ThemeData t, List<WordRoot> list) {
    if (list.isEmpty) {
      return SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        sliver: SliverToBoxAdapter(child: Text(L('Bu aramayla eşleşen bir şey yok.', 'Nothing matches this search.'), style: t.textTheme.bodyMedium)),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      sliver: SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 260, mainAxisSpacing: 10, crossAxisSpacing: 10, mainAxisExtent: 142),
        itemCount: list.length,
        itemBuilder: (context, i) => _tile(t, list[i]),
      ),
    );
  }

  Widget _tile(ThemeData t, WordRoot r) {
    final cs = t.colorScheme;
    final saved = r.words.where((w) => widget.app.user.statuses[w.word] != null).length;
    return Material(
      color: cs.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: cs.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('root-${r.id}'),
        onTap: () async {
          await openRoot(context, widget.app, r);
          if (mounted) setState(() {});
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              RootBadge(r, size: 46),
              const Spacer(),
              _Stars(rootStars(widget.app, r)),
            ]),
            const SizedBox(height: 8),
            Text(r.meaning, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(
              r.words.take(3).map((w) => w.word).join(', '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: enStyle(t, t.textTheme.bodySmall, false),
            ),
            const Spacer(),
            Row(children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: saved / r.words.length,
                    minHeight: 5,
                    color: kindColor(t, r.kind),
                    backgroundColor: cs.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text('$saved/${r.words.length}', style: t.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// "Prefix · Root · Suffix" in their colours, with the counts.
class _Legend extends StatelessWidget {
  final WordRoots rs;
  const _Legend(this.rs);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final words = rs.all.fold<int>(0, (n, r) => n + r.words.length);
    Widget dot(Color c, String s) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(s, style: t.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600)),
        ]);
    return Wrap(spacing: 14, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      dot(prefixColor(t), L('${rs.prefixes.length} ön ek', '${rs.prefixes.length} prefixes')),
      dot(rootColor(t), L('${rs.roots.length} kök', '${rs.roots.length} roots')),
      dot(suffixColor(t), L('${rs.suffixes.length} son ek', '${rs.suffixes.length} suffixes')),
      Text(L('$words kelime', '$words words'), style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
    ]);
  }
}

/// The root of the day: a deep brown card with the root in big gold
/// letters and three of its words.
class _DayCard extends StatelessWidget {
  final AppState app;
  final WordRoot root;
  final WordRoots all;
  const _DayCard({required this.app, required this.root, required this.all});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    // Always dark: the same look by day and by night, like a book cover.
    final dark = buildTheme(Brightness.dark);
    const ink = Color(0xFFF2EADB);
    return Theme(
      data: dark,
      child: Container(
        key: const ValueKey('root-of-the-day'),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A2A17), Color(0xFF1C140C)]),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: t.brightness == Brightness.dark ? 0.4 : 0.18), blurRadius: 18, offset: const Offset(0, 6))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.wb_sunny_outlined, size: 16, color: Brand.goldLight),
            const SizedBox(width: 6),
            Text(upperUi(L('Günün kökü', 'Root of the day')),
                style: dark.textTheme.labelMedium?.copyWith(letterSpacing: 1.2, color: Brand.goldLight, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(root.origin, style: dark.textTheme.labelMedium?.copyWith(color: const Color(0xFFA99D89))),
          ]),
          const SizedBox(height: 10),
          Text(root.label, style: const TextStyle(fontFamily: readingFont, fontSize: 40, fontWeight: FontWeight.w700, height: 1.05, color: Brand.goldLight)),
          const SizedBox(height: 2),
          Text(root.meaning, style: const TextStyle(fontSize: 24, height: 1.25, color: ink, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          for (final w in root.words.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                RootSplit(w, size: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(rootWordMeaning(app, w.word, max: 1) ?? '',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: dark.textTheme.bodyMedium?.copyWith(color: const Color(0xFFD9CDB6))),
                ),
              ]),
            ),
          const SizedBox(height: 8),
          Wrap(spacing: 10, runSpacing: 10, children: [
            GoldButton(
              key: const ValueKey('day-play'),
              icon: Icons.sports_esports_outlined,
              label: L('Oyna', 'Play'),
              onPressed: () => openPractice(context, app, [root], root: root),
            ),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: ink, side: const BorderSide(color: Color(0x55F2EADB)), minimumSize: const Size(0, 44)),
              onPressed: () => openRoot(context, app, root),
              child: Text(L('Ailesini gör (${root.words.length})', 'See its family (${root.words.length})')),
            ),
          ]),
        ]),
      ),
    );
  }
}

// ----------------------------------------------------------------- one root

/// One root or affix: what it means, what it does, and every word built
/// with it. From here the words go to My Words, or into a game.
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
    final c = kindColor(t, r.kind);
    final notSaved = [for (final w in r.words) if (app.user.statuses[w.word] == null) w.word];
    final title = switch (r.kind) {
      RootKind.root => L('Kök: ${r.mark}', 'Root: ${r.mark}'),
      RootKind.prefix => L('Ön ek: ${r.mark}', 'Prefix: ${r.mark}'),
      RootKind.suffix => L('Son ek: ${r.mark}', 'Suffix: ${r.mark}'),
    };
    final first = r.words.first;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              decoration: BoxDecoration(
                color: c.withValues(alpha: t.brightness == Brightness.dark ? 0.13 : 0.08),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: c.withValues(alpha: 0.3)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.spa_outlined, size: 18, color: c),
                  const SizedBox(width: 6),
                  Text(upperUi(r.origin), style: t.textTheme.labelMedium?.copyWith(letterSpacing: 1.0, color: c, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  _Stars(rootStars(app, r), size: 18),
                ]),
                const SizedBox(height: 8),
                Text(r.label, style: TextStyle(fontFamily: readingFont, fontSize: 36, fontWeight: FontWeight.w700, height: 1.1, color: c)),
                const SizedBox(height: 4),
                Text(r.meaning, style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: cs.onSurface)),
                if (r.does != null) ...[
                  const SizedBox(height: 6),
                  Text(r.does!, style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant, height: 1.4)),
                ],
                const SizedBox(height: 12),
                // The formula on the first word: "pre + dict → predict".
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(14)),
                  child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
                    for (var i = 0; i < first.parts.length; i++) ...[
                      if (i > 0) Text('+', style: TextStyle(color: cs.outline, fontWeight: FontWeight.w700)),
                      Text(first.parts[i].text,
                          style: TextStyle(fontFamily: readingFont, fontSize: 18, fontWeight: FontWeight.w700, color: _partColor(t, first, i, r.kind))),
                    ],
                    Icon(Icons.arrow_forward_rounded, size: 18, color: cs.onSurfaceVariant),
                    Text(first.word, style: TextStyle(fontFamily: readingFont, fontSize: 18, fontWeight: FontWeight.w700, color: cs.onSurface)),
                    if (rootWordMeaning(app, first.word, max: 1) case final m?)
                      Text('($m)', style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                  ]),
                ),
                const SizedBox(height: 14),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  GoldButton(
                    key: const ValueKey('root-practice'),
                    icon: Icons.sports_esports_outlined,
                    label: L('Oyna', 'Play'),
                    onPressed: () async {
                      await openPractice(context, app, [r], root: r);
                      if (mounted) setState(() {});
                    },
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('root-save-all'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                    icon: Icon(notSaved.isEmpty ? Icons.bookmark_added_outlined : Icons.bookmark_add_outlined, size: 18),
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
            SectionLabel(L('${r.words.length} kelime', '${r.words.length} words')),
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
                  RootSplit(w, size: 19, kind: widget.root.kind),
                  if (m != null) ...[
                    const SizedBox(height: 2),
                    Text(m, style: trStyle(t, t.textTheme.bodyLarge)),
                  ],
                  const SizedBox(height: 4),
                  DefaultTextStyle.merge(style: t.textTheme.bodySmall, child: RootParts(w, app: widget.app, kind: widget.root.kind)),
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

// ----------------------------------------------------------------- the game

/// One question. [toMeaning]: the word in its parts, pick its Turkish.
/// Otherwise: the Turkish, pick the word (each shown in its parts).
class RootQuestion {
  final WordRoot root;
  final RootWord word;
  final bool toMeaning;
  final String answer;
  final List<String> options;
  const RootQuestion(this.root, this.word, this.answer, this.options, {this.toMeaning = true});
}

/// Questions over [pool]: each word with a known Turkish at most once, three
/// wrong options from the same root first, then from the others. Every
/// third question asks the other way round (meaning → word).
List<RootQuestion> rootQuestions(List<WordRoot> pool, List<WordRoot> all, String? Function(String) meaning, {Random? rnd, int max = 8}) {
  rnd ??= Random();
  final items = <(WordRoot, RootWord, String)>[];
  final seen = <String>{};
  for (final r in pool) {
    for (final w in r.words) {
      final m = meaning(w.word);
      if (m != null && m.isNotEmpty && seen.add(w.word)) items.add((r, w, m));
    }
  }
  items.shuffle(rnd);
  final otherWords = <(String, String)>[
    for (final r in all)
      if (!pool.contains(r))
        for (final w in r.words.take(3))
          if (meaning(w.word) case final m?) (w.word, m),
  ]..shuffle(rnd);
  final out = <RootQuestion>[];
  for (final (r, w, m) in items.take(max)) {
    final toMeaning = out.length % 3 != 2;
    final same = [for (final x in items) if (x.$2.word != w.word) (x.$2.word, x.$3)]..shuffle(rnd);
    final wrong = <String>{};
    for (final (ow, om) in [...same, ...otherWords]) {
      if (wrong.length == 3) break;
      if (om == m || ow == w.word) continue;
      wrong.add(toMeaning ? om : ow);
    }
    final answer = toMeaning ? m : w.word;
    out.add(RootQuestion(r, w, answer, [answer, ...wrong]..shuffle(rnd), toMeaning: toMeaning));
  }
  return out;
}

/// "Guess from the parts": a short game over one root, or over a whole list.
/// A streak counter, the parts explained after each answer, stars at the end;
/// missed words can go to My Words for review.
class RootPracticePage extends StatefulWidget {
  final AppState app;

  /// The root played, or null for a mixed game over [pool].
  final WordRoot? root;
  final List<WordRoot>? pool;
  final Random? rnd;
  const RootPracticePage({super.key, required this.app, this.root, this.pool, this.rnd});

  @override
  State<RootPracticePage> createState() => _RootPracticePageState();
}

class _RootPracticePageState extends State<RootPracticePage> {
  late List<RootQuestion> qs = _make();
  int at = 0;
  String? picked;
  final missed = <String>[];
  int right = 0, streak = 0, bestStreak = 0;
  bool saved = false;

  List<WordRoot> get _pool => widget.pool ?? [?widget.root];

  List<RootQuestion> _make() => rootQuestions(
        _pool,
        WordRoots.loaded?.all ?? _pool,
        (w) => rootWordMeaning(widget.app, w),
        rnd: widget.rnd,
      );

  void _pick(String o) {
    if (picked != null) return;
    setState(() {
      picked = o;
      if (o == qs[at].answer) {
        right++;
        streak++;
        bestStreak = max(bestStreak, streak);
      } else {
        streak = 0;
        missed.add(qs[at].word.word);
      }
    });
  }

  void _next() => setState(() {
        at++;
        picked = null;
        if (at >= qs.length && widget.root != null) _saveStars(widget.app, widget.root!, starsFor(right, qs.length));
      });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final done = at >= qs.length;
    final title = widget.root == null ? L('Karışık oyun', 'Mixed game') : L('Parçalardan tahmin et: ${widget.root!.mark}', 'Guess from the parts: ${widget.root!.mark}');
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: qs.isEmpty
              ? Center(child: Text(L('Bu listede soru hazırlanacak kelime yok.', 'No words to ask about in this list.')))
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: done ? _result(t) : _question(t, cs)),
        ),
      ),
    );
  }

  Widget _streakChip(ThemeData t) {
    final on = streak >= 2;
    final c = on ? const Color(0xFFE8710A) : t.colorScheme.onSurfaceVariant;
    return AnimatedContainer(
      duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: on ? 0.15 : 0.08), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.local_fire_department_rounded, size: 18, color: c),
        const SizedBox(width: 4),
        Text(L('Seri $streak', 'Streak $streak'), style: t.textTheme.labelLarge?.copyWith(color: c, fontWeight: FontWeight.w700)),
      ]),
    );
  }

  List<Widget> _question(ThemeData t, ColorScheme cs) {
    final q = qs[at];
    final kind = q.root.kind;
    final byWord = {for (final x in qs) x.word.word: x.word};
    for (final r in WordRoots.loaded?.all ?? const <WordRoot>[]) {
      for (final w in r.words) {
        byWord.putIfAbsent(w.word, () => w);
      }
    }
    return [
      Row(children: [
        Text(L('Soru ${at + 1} / ${qs.length}', 'Question ${at + 1} of ${qs.length}'), style: t.textTheme.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
        const Spacer(),
        _streakChip(t),
      ]),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(value: (at + (picked == null ? 0 : 1)) / qs.length, minHeight: 6),
      ),
      const SizedBox(height: 16),
      PanelCard(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
        child: q.toMeaning
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                RootSplit(q.word, size: 32, kind: kind),
                const SizedBox(height: 10),
                RootParts(q.word, app: widget.app, kind: kind),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(L('Hangi kelime bu anlama gelir?', 'Which word means this?'), style: t.textTheme.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
                const SizedBox(height: 6),
                Text(rootWordMeaning(widget.app, q.word.word) ?? '', style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(L('İpucu: ${q.root.mark} = ${q.root.meaning}', 'Hint: ${q.root.mark} = ${q.root.meaning}'),
                    style: t.textTheme.bodyMedium?.copyWith(color: kindColor(t, kind), fontWeight: FontWeight.w600)),
              ]),
      ),
      const SizedBox(height: 16),
      if (q.toMeaning)
        Text(L('Parçalara bakarak tahmin et: bu kelime ne demek?', 'Use the parts to guess: what does this word mean?'), style: t.textTheme.titleSmall),
      const SizedBox(height: 10),
      for (final o in q.options) _option(t, cs, q, o, byWord[o]),
      if (picked != null) ...[
        const SizedBox(height: 6),
        _explain(t, cs, q),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: GoldButton(
            key: const ValueKey('root-next'),
            label: at + 1 < qs.length ? L('Sonraki', 'Next') : L('Sonucu gör', 'See the result'),
            icon: Icons.arrow_forward_rounded,
            trailingIcon: true,
            onPressed: _next,
          ),
        ),
      ],
    ];
  }

  /// After an answer: why — the parts and the meaning together.
  Widget _explain(ThemeData t, ColorScheme cs, RootQuestion q) {
    final good = picked == q.answer;
    final c = good ? learnedColor : cs.error;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(14), border: Border.all(color: c.withValues(alpha: 0.4))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(good ? L('Doğru! Parçalar ipucu verdi.', 'Right! The parts gave it away.') : L('Bu sefer olmadı. Parçalara bak:', 'Not this time. Look at the parts:'),
            style: t.textTheme.titleSmall?.copyWith(color: c, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        RootSplit(q.word, size: 20, kind: q.root.kind),
        const SizedBox(height: 4),
        RootParts(q.word, app: widget.app, kind: q.root.kind),
        const SizedBox(height: 4),
        Text('→ ${rootWordMeaning(widget.app, q.word.word) ?? ''}', style: trStyle(t, t.textTheme.bodyLarge)),
      ]),
    );
  }

  Widget _option(ThemeData t, ColorScheme cs, RootQuestion q, String o, RootWord? asWord) {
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
          key: ValueKey('opt-$o'),
          onTap: () => _pick(o),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Expanded(
                  child: !q.toMeaning && asWord != null
                      ? RootSplit(asWord, size: 19, kind: q.root.kind)
                      : Text(o, style: trStyle(t, t.textTheme.bodyLarge)),
                ),
                if (good) Icon(Icons.check_circle_rounded, color: learnedColor, semanticLabel: L('doğru', 'right')),
                if (bad) Icon(Icons.cancel_rounded, color: cs.error, semanticLabel: L('yanlış', 'wrong')),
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
    final stars = starsFor(right, qs.length);
    final head = switch (stars) {
      3 => L('Kusursuz!', 'Perfect!'),
      2 => L('Çok iyi!', 'Great job!'),
      1 => L('Güzel başlangıç', 'Good start'),
      _ => L('Biraz daha çalışalım', 'Let\'s practise a bit more'),
    };
    return [
      const SizedBox(height: 16),
      Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: MediaQuery.of(context).disableAnimations ? 1 : 0.6, end: 1),
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutBack,
          builder: (_, s, child) => Transform.scale(scale: s, child: child),
          child: _Stars(stars, size: 52),
        ),
      ),
      const SizedBox(height: 10),
      Center(child: Text(head, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700))),
      const SizedBox(height: 4),
      Center(
        child: Text(L('${qs.length} sorudan $right doğru', '$right of ${qs.length} correct'),
            style: t.textTheme.titleMedium?.copyWith(color: cs.onSurfaceVariant), textAlign: TextAlign.center),
      ),
      if (bestStreak >= 2) ...[
        const SizedBox(height: 6),
        Center(
          child: Text(L('En uzun seri: $bestStreak', 'Longest streak: $bestStreak'),
              style: t.textTheme.bodyMedium?.copyWith(color: const Color(0xFFE8710A), fontWeight: FontWeight.w700)),
        ),
      ],
      const SizedBox(height: 16),
      if (missed.isNotEmpty) ...[
        PanelCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L('Kaçırdıkların', 'Missed'), style: t.textTheme.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 6),
            for (final w in missed)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: w, style: enStyle(t, t.textTheme.bodyLarge)),
                  TextSpan(text: '  ${rootWordMeaning(app, w) ?? ''}', style: trStyle(t, t.textTheme.bodyMedium, false)),
                ])),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        Center(
          child: OutlinedButton.icon(
            key: const ValueKey('root-save-missed'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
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
      ],
      const SizedBox(height: 10),
      Center(
        child: TextButton.icon(
          key: const ValueKey('root-again'),
          icon: const Icon(Icons.refresh_rounded),
          label: Text(L('Yeniden oyna', 'Play again')),
          onPressed: () => setState(() {
            qs = _make();
            at = 0;
            picked = null;
            right = streak = bestStreak = 0;
            missed.clear();
            saved = false;
          }),
        ),
      ),
    ];
  }
}
