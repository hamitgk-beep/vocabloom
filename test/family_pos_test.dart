// A word that is both a verb and a noun ("concern") has a meaning and an
// example of its own in each row of its word family, and no row shows a
// sentence that uses the word as another part of speech.
import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:kelime_okur/nlp/word_family.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late DictDb d;
  setUpAll(() {
    d = DictDb();
    d.db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
    d.load();
  });

  FamilyEntry entry(String root, String word, String pos) =>
      offlineFamily(d, root)!.entries.firstWhere((e) => e.word == word && e.pos == pos);

  test('concern: the verb and the noun each have their own meaning and example', () {
    final v = entry('concern', 'concern', 'v');
    final n = entry('concern', 'concern', 'n');
    expect(v.tr, contains('ilgilendirmek'));
    expect(n.tr, contains('endişe'));
    expect(v.exEn, isNot(n.exEn));
    expect(v.exEn, isNot(contains('was concerned')));
    expect(n.exEn, isNot(contains('was concerned')));
  });

  test('unconcern (noun) does not show a sentence with "unconcerned"', () {
    final e = offlineFamily(d, 'concern')!.negatives.firstWhere((e) => e.word == 'unconcern');
    expect(e.exEn ?? '', isNot(contains('unconcerned')));
  });

  test('sentiment leads with its checked meaning, not a rare one', () {
    final f = offlineFamily(d, 'sentiment')!;
    expect(f.rootTr, contains('duygu'));
    expect(entry('sentiment', 'sentiment', 'n').tr, contains('duygu'));
  });

  test('cause, act, feel: verb and noun rows no longer share one meaning', () {
    for (final w in ['cause', 'act', 'feel']) {
      expect(entry(w, w, 'v').tr, isNot(entry(w, w, 'n').tr), reason: w);
    }
  });

  test('a family never shows the same example twice', () {
    for (final w in ['concern', 'cause', 'act', 'feel', 'plant', 'find', 'leave']) {
      final ex = [for (final e in offlineFamily(d, w)!.entries) if (e.exEn != null) e.exEn];
      expect(ex.length, ex.toSet().length, reason: w);
    }
  });

  test('exampleFits tells the part of speech from the sentence', () {
    expect(exampleFits('I was concerned.', 'concern', 'v'), isFalse);
    expect(exampleFits('That concerns me.', 'concern', 'v', ambiguous: true), isTrue);
    expect(exampleFits('That concerns me.', 'concern', 'n', ambiguous: true), isFalse);
    expect(exampleFits('Safety is our main concern.', 'concern', 'n', ambiguous: true), isTrue);
    expect(exampleFits('Tom is unconcerned.', 'unconcern', 'n'), isFalse);
    expect(exampleFits('We planted trees.', 'plant', 'v'), isTrue);
    expect(exampleFits('He stopped the car.', 'stop', 'v'), isTrue);
  });
}
