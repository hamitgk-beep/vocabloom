// The bundled word-root list (assets/roots/roots.json): every split adds up
// to its word, every word has its root and a known prefix meaning, and every
// word is in the dictionary (its Turkish comes from there).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:kelime_okur/nlp/word_roots.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  final raw = File('assets/roots/roots.json').readAsStringSync();
  final roots = WordRoots.parse(raw);

  test('the list declares its source, licence and that it is AI-written', () {
    expect(roots.meta['license'], 'CC BY-SA 4.0');
    expect(roots.meta['ai'], isTrue);
    expect(roots.meta['source'], contains('AI'));
  });

  test('every word has exactly its root marked, and its parts spell it', () {
    for (final r in roots.roots) {
      expect(r.words, isNotEmpty, reason: r.id);
      for (final w in r.words) {
        expect(w.parts.where((p) => p.isRoot).length, 1, reason: '${r.id}: ${w.word}');
        expect(w.parts.map((p) => p.text).join(), w.word);
        expect(r.forms, contains(w.parts.firstWhere((p) => p.isRoot).text));
      }
    }
  });

  test('every part before the root has a meaning', () {
    for (final r in roots.roots) {
      for (final w in r.words) {
        final at = w.parts.indexWhere((p) => p.isRoot);
        for (final p in w.parts.take(at)) {
          expect(p.tr, isNotNull, reason: '${w.word}: ${p.text}');
          expect(p.en, isNotNull, reason: '${w.word}: ${p.text}');
        }
      }
    }
  });

  test('a suffix that looks like a prefix is not explained as one', () {
    final vital = roots.of('vital').single.$2;
    expect(vital.parts.last.text, 'al');
    // Explained as the suffix -al, never as the prefix ad- ("-e doğru").
    expect(vital.parts.last.tr, isNot('-e doğru'));
    expect(vital.parts.last.tr, roots.suffixes.firstWhere((s) => s.forms.contains('al')).tr);
    final allocate = roots.of('allocate').single.$2;
    expect(allocate.parts.first.tr, '-e doğru');
  });

  test('a word under two roots is found under both', () {
    expect(roots.of('manuscript').map((e) => e.$1.id), containsAll(['scrib', 'manu']));
    expect(roots.of('Predict').single.$2.explained.map((p) => '${p.text}=${p.tr}'), ['pre=önce', 'dict=söylemek']);
    expect(roots.of('table'), isEmpty);
  });

  test('no word is listed twice under the same root', () {
    for (final r in roots.roots) {
      final ws = r.words.map((w) => w.word).toList();
      expect(ws.toSet().length, ws.length, reason: r.id);
    }
  });

  test('affixes: the affix is marked, the parts spell the word, the base is named', () {
    expect(roots.prefixes.length, greaterThan(25));
    expect(roots.suffixes.length, greaterThan(25));
    for (final a in [...roots.prefixes, ...roots.suffixes]) {
      expect(a.does, isNotNull, reason: a.id);
      for (final w in a.words) {
        final marked = w.parts.where((p) => p.isRoot).toList();
        expect(marked, hasLength(1), reason: w.word);
        expect(a.forms, contains(marked.single.text), reason: w.word);
        expect(w.parts.where((p) => !p.isRoot).every((p) => p.base != null && p.base!.isNotEmpty), isTrue, reason: w.word);
      }
    }
    final teacher = roots.of('teacher').single.$2;
    expect(teacher.parts.map((p) => p.text), ['teach', 'er']);
    expect(teacher.parts.first.base, 'teach');
    final happiness = roots.of('happiness').single.$2;
    expect(happiness.parts.first.base, 'happy');
    expect(roots.of('unhappy').single.$1.label, 'un-');
    expect(roots.byId('in', RootKind.prefix)!.label, 'in- / im- / il- / ir-');
  });

  test('ids are unique within each kind', () {
    for (final k in RootKind.values) {
      final ids = roots.ofKind(k).map((r) => r.id).toList();
      expect(ids.toSet().length, ids.length, reason: k.name);
    }
  });

  test('every word, and every base word, is in the dictionary with a Turkish meaning', () {
    final d = DictDb();
    d.db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
    d.load();
    bool hasTr(String w) {
      final info = d.lookup(w);
      return info.trFreeDict.isNotEmpty || info.senses.any((s) => s.tr.isNotEmpty) || d.ownSenses(w).isNotEmpty;
    }

    final missing = <String>{};
    for (final r in roots.all) {
      for (final w in r.words) {
        if (!hasTr(w.word)) missing.add(w.word);
        for (final p in w.parts) {
          if (p.base != null && !hasTr(p.base!)) missing.add('base:${p.base}');
        }
      }
    }
    expect(missing, isEmpty);
  });

  test('a word under two roots is split the same way in both (bene·vol·ent)', () {
    final split = <String, String>{};
    final differ = <String>[];
    for (final r in roots.roots) {
      for (final w in r.words) {
        final s = w.parts.map((p) => p.text).join('·');
        final before = split.putIfAbsent(w.word, () => s);
        if (before != s) differ.add('${w.word}: $before / $s');
      }
    }
    expect(differ, isEmpty);
  });
}
