import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../l10n.dart';

/// One piece of a split word ("pre", "dict", "ion"), with its meaning when
/// it is a prefix or a root the list knows.
class RootPart {
  final String text;
  final String? tr, en;

  /// True for the root (or the affix) the word is listed under.
  final bool isRoot;

  /// For a word listed under an affix: the English word the rest of it comes
  /// from ("happy" in happi·ness). Its Turkish comes from the dictionary.
  final String? base;

  /// A root of another family inside this word (graph in bio·graph·y).
  final bool otherRoot;
  const RootPart(this.text, {this.tr, this.en, this.isRoot = false, this.base, this.otherRoot = false});

  String? get meaning => uiEnglish ? en ?? tr : tr;
}

/// A word of a root's family, split into parts: "pre·dict".
class RootWord {
  final String word;
  final List<RootPart> parts;
  const RootWord(this.word, this.parts);

  /// The parts that carry a meaning: the prefixes, roots, affixes and base
  /// words ("pre = önce").
  List<RootPart> get explained => [for (final p in parts) if (p.meaning != null || p.base != null) p];
}

enum RootKind { root, prefix, suffix }

/// A Latin or Greek root ("dict = söylemek"), or a prefix ("un-") or a
/// suffix ("-er"), and the words built with it.
class WordRoot {
  final String id;
  final RootKind kind;
  final List<String> forms;

  /// "la", "gr" or "la+gr"; empty for affixes.
  final String lang;
  final String tr, en;

  /// For an affix: what it does to a word ("Fiile eklenir, isim yapar.").
  final String? doesTr, doesEn;
  final List<RootWord> words;
  const WordRoot(this.id, this.forms, this.lang, this.tr, this.en, this.words,
      {this.kind = RootKind.root, this.doesTr, this.doesEn});

  String get meaning => uiEnglish ? en : tr;
  String? get does => uiEnglish ? doesEn ?? doesTr : doesTr;
  bool get isAffix => kind != RootKind.root;

  /// "dict / dic", "un-", "-er / -or".
  String get label => switch (kind) {
        RootKind.root => forms.join(' / '),
        RootKind.prefix => forms.map((f) => '$f-').join(' / '),
        RootKind.suffix => forms.map((f) => '-$f').join(' / '),
      };

  /// The short mark: "dict", "un-", "-er".
  String get mark => switch (kind) {
        RootKind.root => forms.first,
        RootKind.prefix => '${forms.first}-',
        RootKind.suffix => '-${forms.first}',
      };

  String get origin => switch (kind) {
        RootKind.prefix => L('Ön ek', 'Prefix'),
        RootKind.suffix => L('Son ek', 'Suffix'),
        _ => switch (lang) {
            'gr' => L('Yunanca', 'Greek'),
            'la+gr' => L('Latince ve Yunanca', 'Latin and Greek'),
            _ => L('Latince', 'Latin'),
          },
      };
}

/// The bundled root and affix list (assets/roots/roots.json). Written for
/// Storilex with AI help; the Turkish meanings of the words come from the
/// dictionary.
class WordRoots {
  final List<WordRoot> roots;
  final List<WordRoot> prefixes;
  final List<WordRoot> suffixes;
  final Map<String, dynamic> meta;
  final Map<String, List<(WordRoot, RootWord)>> _byWord;
  WordRoots._(this.roots, this.prefixes, this.suffixes, this.meta, this._byWord);

  /// Already loaded, or null. Tests may set it to use their own list.
  static WordRoots? loaded;
  static Future<WordRoots>? _loading;

  /// Loaded once from the app bundle.
  static Future<WordRoots> load() {
    if (loaded != null) return Future.value(loaded);
    return _loading ??= rootBundle.loadString('assets/roots/roots.json').then((s) => loaded = parse(s));
  }

  List<WordRoot> get all => [...roots, ...prefixes, ...suffixes];

  List<WordRoot> ofKind(RootKind k) => switch (k) {
        RootKind.root => roots,
        RootKind.prefix => prefixes,
        RootKind.suffix => suffixes,
      };

  static WordRoots parse(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    final parts = <String, (String, String)>{
      for (final e in (j['parts'] as Map<String, dynamic>).entries) e.key: ((e.value as List)[0] as String, (e.value as List)[1] as String),
    };
    final raw = (j['roots'] as List).cast<Map<String, dynamic>>();
    // Any root's form can explain a part of another root's word
    // ("tele·vis·ion" under tele: vis = görmek).
    final rootForms = <String, (String, String)>{};
    for (final r in raw) {
      for (final f in (r['forms'] as List).cast<String>()) {
        rootForms.putIfAbsent(f, () => (r['tr'] as String, r['en'] as String));
      }
    }
    // What a suffix at the end of a root's word means ("sent·i·ment": -ment),
    // from the suffix list, the first meaning of a form listed twice.
    final suffixGloss = <String, (String, String)>{};
    for (final a in ((j['affixes'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      if (a['kind'] != 'suffix') continue;
      for (final f in (a['forms'] as List).cast<String>()) {
        suffixGloss.putIfAbsent(f, () => (a['tr'] as String, a['en'] as String));
      }
    }
    if (suffixGloss['tion'] case final t?) suffixGloss.putIfAbsent('ion', () => t);
    // Checked by hand (2026-12-04): what one part means in one word, where the
    // rules above get it wrong or say nothing ("evident": ent = sıfat yapan ek,
    // not "işi yapan kişi"). Word -> part -> [tr, en].
    final partFixes = <String, Map<String, (String, String)>>{
      for (final e in ((j['part_fixes'] as Map<String, dynamic>?) ?? const {}).entries)
        e.key: {
          for (final f in (e.value as Map<String, dynamic>).entries)
            f.key: ((f.value as List)[0] as String, (f.value as List)[1] as String),
        },
    };
    final byWord = <String, List<(WordRoot, RootWord)>>{};
    void index(WordRoot root) {
      for (final w in root.words) {
        (byWord[w.word] ??= []).add((root, w));
      }
    }

    final roots = <WordRoot>[];
    for (final r in raw) {
      final forms = (r['forms'] as List).cast<String>();
      final words = <RootWord>[];
      for (final w in (r['words'] as List).cast<String>()) {
        final segs = w.split('·');
        final rootAt = segs.indexWhere((s) => forms.contains(s));
        final fixes = partFixes[segs.map((s) => s.split('~').first).join()];
        final out = <RootPart>[];
        for (var i = 0; i < segs.length; i++) {
          final s = segs[i];
          final text = s.split('~').first;
          if (i == rootAt) {
            out.add(RootPart(text, tr: r['tr'] as String, en: r['en'] as String, isRoot: true));
            continue;
          }
          if (fixes?[text] case final f?) {
            out.add(RootPart(text, tr: f.$1, en: f.$2));
            continue;
          }
          // Prefixes only before the root: after it "al" is a suffix (vit·al),
          // not ad- (al·locate).
          final prefix = rootAt < 0 || i < rootAt ? parts[s] : null;
          // Another root's form explains a part only when it is long enough
          // not to be a suffix by chance (tract·or is not "or = ağız").
          final known = prefix ?? (s.length >= 3 ? rootForms[s] : null);
          final suffix = known == null && rootAt >= 0 && i == segs.length - 1 && i > rootAt ? suffixGloss[s] : null;
          out.add(RootPart(text, tr: known?.$1 ?? suffix?.$1, en: known?.$2 ?? suffix?.$2, otherRoot: prefix == null && known != null));
        }
        words.add(RootWord(out.map((p) => p.text).join(), out));
      }
      final root = WordRoot(r['id'] as String, forms, r['lang'] as String, r['tr'] as String, r['en'] as String, words);
      roots.add(root);
      index(root);
    }

    // Affixes: "teach·er", "happi·ness|happy" (the base word after "|").
    final prefixes = <WordRoot>[], suffixes = <WordRoot>[];
    for (final a in ((j['affixes'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      final kind = a['kind'] == 'prefix' ? RootKind.prefix : RootKind.suffix;
      final forms = (a['forms'] as List).cast<String>();
      final words = <RootWord>[];
      for (final w in (a['words'] as List).cast<String>()) {
        final bar = w.indexOf('|');
        final segs = (bar < 0 ? w : w.substring(0, bar)).split('·');
        final at = kind == RootKind.prefix ? 0 : segs.length - 1;
        final rest = [for (var i = 0; i < segs.length; i++) if (i != at) segs[i]].join();
        final base = bar < 0 ? rest : w.substring(bar + 1);
        words.add(RootWord(segs.join(), [
          for (var i = 0; i < segs.length; i++)
            i == at ? RootPart(segs[i], tr: a['tr'] as String, en: a['en'] as String, isRoot: true) : RootPart(segs[i], base: base),
        ]));
      }
      final root = WordRoot(a['id'] as String, forms, '', a['tr'] as String, a['en'] as String, words,
          kind: kind, doesTr: a['does_tr'] as String?, doesEn: a['does_en'] as String?);
      (kind == RootKind.prefix ? prefixes : suffixes).add(root);
      index(root);
    }
    return WordRoots._(roots, prefixes, suffixes, (j['meta'] as Map<String, dynamic>?) ?? const {}, byWord);
  }

  /// The roots and affixes a word is built with, with the word's split under
  /// each. Roots first.
  List<(WordRoot, RootWord)> of(String word) => _byWord[word.toLowerCase()] ?? const [];

  WordRoot? byId(String id, [RootKind kind = RootKind.root]) {
    for (final r in ofKind(kind)) {
      if (r.id == id) return r;
    }
    return null;
  }
}
