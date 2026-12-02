// Word-family members whose Turkish or example sentence was missing, filled
// in by Hamit (tools/own_dict/review/apply_family.py).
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

  FamilyEntry entry(String root, String word) => offlineFamily(d, root)!.entries.firstWhere((e) => e.word == word);

  test('a member that had only a guessed Turkish now has the checked one, with an example', () {
    final e = entry('cute', 'cuteness');
    expect(e.tr, 'sevimlilik, tatlılık');
    expect(e.exEn, contains('cuteness'));
    expect(e.exTr, isNotNull);
  });

  test('a member that had Turkish but no example sentence gets one', () {
    final e = entry('salesman', 'salesmanship');
    expect(e.tr, isNotNull);
    expect(e.exEn, isNotNull);
  });

  test('the checked meaning is a sense of its own, not a draft', () {
    expect(d.ownSenses('cuteness').map((o) => o.tr), contains('sevimlilik, tatlılık'));
    expect(d.draftSenses('cuteness').map((o) => o.tr), isNot(contains('sevimlilik, tatlılık')));
  });
}
