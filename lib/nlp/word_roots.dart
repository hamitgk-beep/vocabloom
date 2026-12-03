import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../l10n.dart';

/// One piece of a split word ("pre", "dict", "ion"), with its meaning when
/// it is a prefix or a root the list knows.
class RootPart {
  final String text;
  final String? tr, en;

  /// True for the root the word is listed under.
  final bool isRoot;
  const RootPart(this.text, {this.tr, this.en, this.isRoot = false});

  String? get meaning => uiEnglish ? en ?? tr : tr;
}

/// A word of a root's family, split into parts: "pre·dict".
class RootWord {
  final String word;
  final List<RootPart> parts;
  const RootWord(this.word, this.parts);

  /// The parts that carry a meaning: the prefixes and roots ("pre = önce").
  List<RootPart> get explained => [for (final p in parts) if (p.meaning != null) p];
}

/// A Latin or Greek root: "dict = söylemek" and the words built on it.
class WordRoot {
  final String id;
  final List<String> forms;

  /// "la", "gr" or "la+gr".
  final String lang;
  final String tr, en;
  final List<RootWord> words;
  const WordRoot(this.id, this.forms, this.lang, this.tr, this.en, this.words);

  String get meaning => uiEnglish ? en : tr;

  /// "dict / dic".
  String get label => forms.join(' / ');

  String get origin => switch (lang) {
        'gr' => L('Yunanca', 'Greek'),
        'la+gr' => L('Latince ve Yunanca', 'Latin and Greek'),
        _ => L('Latince', 'Latin'),
      };
}

/// The bundled root list (assets/roots/roots.json). Written for Storilex
/// with AI help; the Turkish meanings of the words come from the dictionary.
class WordRoots {
  final List<WordRoot> roots;
  final Map<String, dynamic> meta;
  final Map<String, List<(WordRoot, RootWord)>> _byWord;
  WordRoots._(this.roots, this.meta, this._byWord);

  /// Already loaded, or null. Tests may set it to use their own list.
  static WordRoots? loaded;
  static Future<WordRoots>? _loading;

  /// Loaded once from the app bundle.
  static Future<WordRoots> load() {
    if (loaded != null) return Future.value(loaded);
    return _loading ??= rootBundle.loadString('assets/roots/roots.json').then((s) => loaded = parse(s));
  }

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
    final roots = <WordRoot>[];
    final byWord = <String, List<(WordRoot, RootWord)>>{};
    for (final r in raw) {
      final forms = (r['forms'] as List).cast<String>();
      final words = <RootWord>[];
      for (final w in (r['words'] as List).cast<String>()) {
        final segs = w.split('·');
        final rootAt = segs.indexWhere((s) => forms.contains(s));
        final out = <RootPart>[];
        for (var i = 0; i < segs.length; i++) {
          final s = segs[i];
          final text = s.split('~').first;
          if (i == rootAt) {
            out.add(RootPart(text, tr: r['tr'] as String, en: r['en'] as String, isRoot: true));
            continue;
          }
          // Prefixes only before the root: after it "al" is a suffix (vit·al),
          // not ad- (al·locate).
          final known = (rootAt < 0 || i < rootAt ? parts[s] : null) ?? rootForms[s];
          out.add(RootPart(text, tr: known?.$1, en: known?.$2));
        }
        words.add(RootWord(out.map((p) => p.text).join(), out));
      }
      final root = WordRoot(r['id'] as String, forms, r['lang'] as String, r['tr'] as String, r['en'] as String, words);
      roots.add(root);
      for (final w in words) {
        (byWord[w.word] ??= []).add((root, w));
      }
    }
    return WordRoots._(roots, (j['meta'] as Map<String, dynamic>?) ?? const {}, byWord);
  }

  /// The roots a word is built on, with the word's split under each.
  List<(WordRoot, RootWord)> of(String word) => _byWord[word.toLowerCase()] ?? const [];

  WordRoot? byId(String id) {
    for (final r in roots) {
      if (r.id == id) return r;
    }
    return null;
  }
}
