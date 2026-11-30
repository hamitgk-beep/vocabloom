// Wrong, archaic and vulgar Turkish meanings taken out of the bundled
// dictionary (tools/own_dict/fixes/meaning_cleanup.py), and WordNet senses
// listed by how often they are used ("behind": "geride" before "popo").
import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:sqlite3/sqlite3.dart';

DictDb _open() {
  final d = DictDb();
  d.db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
  d.load();
  return d;
}

List<String> _words(Iterable<String> lines) =>
    [for (final l in lines) ...l.split(RegExp('[,;]')).map((t) => t.trim().toLowerCase())];

void main() {
  late DictDb d;
  setUpAll(() => d = _open());

  test('"when" no longer has the Ottoman "haçan"', () {
    final tr = _words(d.lookup('when').trFreeDict);
    expect(tr, contains('ne zaman'));
    expect(tr, isNot(contains('haçan')));
  });

  test('"behind": no vulgar meaning, and the buttocks sense comes after the adverb senses', () {
    final info = d.lookup('behind');
    final all = _words([...info.trFreeDict, for (final s in info.senses) ...s.tr]);
    expect(all, isNot(contains('göt')));
    expect(all, contains('arkasında'));
    final shown = [for (final s in d.byUse('behind', info.senses)) if (s.tr.isNotEmpty) s];
    expect(shown.first.pos, 'r');
    expect(shown.first.tr, contains('geride'));
    expect(shown.indexWhere((s) => s.tr.contains('popo')), greaterThan(0));
  });

  test('common words lost their slurs and vulgar slang', () {
    for (final (w, bad) in [
      ('huge', 'pezevenk'),
      ('fruit', 'ibne'),
      ('queen', 'ibne'),
      ('lay', 'sikmek'),
      ('ball', 'taşak'),
      ('make', 'sıçmak'),
      ('seat', 'göt'),
    ]) {
      final info = d.lookup(w);
      final all = _words([...info.trFreeDict, for (final s in info.senses) ...s.tr]);
      expect(all, isNot(contains(bad)), reason: w);
      expect(info.trFreeDict, isNotEmpty, reason: w);
    }
  });

  test('vulgar English words keep their honest translation', () {
    expect(_words(d.lookup('shit').trFreeDict), contains('bok'));
    expect(_words(d.lookup('whore').trFreeDict), contains('orospu'));
  });

  test('archaic or dialect words of frequent words are gone, the meanings people use stay', () {
    expect(_words(d.lookup('always').trFreeDict), isNot(contains('hemişe')));
    expect(_words(d.lookup('always').trFreeDict), contains('her zaman'));
    expect(_words(d.lookup('million').trFreeDict), isNot(contains('pekmen')));
    expect(_words(d.lookup('million').trFreeDict), contains('milyon'));
  });

  group('wiktionary agree', wiktionaryAgreeTests);

  test('byUse keeps the order of senses it has no counts for', () {
    final s = d.lookup('zzzz-not-a-word').senses;
    expect(d.byUse('zzzz-not-a-word', s), s);
  });
}

/// Draft senses whose Turkish matches Wiktionary (tools/own_dict/fixes/wiktionary_agree.py):
/// shown first and labelled, never counted as a person's check.
void wiktionaryAgreeTests() {
  late DictDb d;
  setUpAll(() => d = _open());

  test('"when": the matching draft sense leads, labelled; the rest stay drafts', () {
    final own = d.ownSenses('when');
    expect(own.first.tr, 'ne zaman');
    expect(own.every((o) => o.wk), isTrue);
    expect(d.lookup('when').trFreeDict.first, 'ne zaman');
    expect(d.draftSenses('when').map((o) => o.tr), contains('-dığında, -dığı zaman'));
    expect(d.ownTier('when'), SourceTier.draft);
  });

  test('a sense with "wk" is checked but not a verified contribution', () {
    final t = DictDb.tiered([
      {'tr': 'gelmek', 'wk': 1},
      {'tr': 'meni'},
    ], false, 'w:test');
    expect([for (final x in t) x.$3], [false, true]);
    expect(DictDb.wiktionaryChecked(t.first.$2), isTrue);
  });
}
