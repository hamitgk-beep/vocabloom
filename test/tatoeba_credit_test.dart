// Tatoeba example sentences carry their sentence id and authors (CC BY 2.0 FR
// asks for the author's name); Storilex's own examples carry none.
import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:kelime_okur/data/tatoeba_credit.dart';
import 'package:kelime_okur/data/tr_en_dict.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('credit line', () {
    expect(tatoebaCredit(1234, 'alice', 'bora'), 'Tatoeba #1234 · alice, bora');
    expect(tatoebaCredit(1234, 'alice', 'alice'), 'Tatoeba #1234 · alice');
    expect(tatoebaCredit(1234, null, ' '), 'Tatoeba #1234');
  });

  test('English dictionary: Tatoeba examples are credited, contributions are not', () {
    final en = DictDb()..db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
    expect(en.exampleCredit('w:run', 'I do run.'), 'Tatoeba #259191 · Zifre, duran');
    expect(en.exampleCredit('w:run', 'She has been successfully running her own software company for five years.'), isNull);
    // Every Tatoeba example has its ids (apply_sources.py); only the 6,388 Storilex contributions have none.
    expect(en.db.select('SELECT count(*) AS n FROM exs WHERE en_id IS NULL').first['n'], 6388);
  });

  test('Turkish dictionary: examples carry their credit', () {
    final tr = TrEnDict(sqlite3.open('assets/tr_en.db', mode: OpenMode.readOnly));
    final ex = tr.entry('ev')!.examples;
    expect(ex.where((x) => x.tatoebaId != null).every((x) => x.credit != null && x.credit!.startsWith('Tatoeba #')), isTrue);
    expect(ex.where((x) => x.tatoebaId == null).every((x) => x.credit == null), isTrue);
  });
}
