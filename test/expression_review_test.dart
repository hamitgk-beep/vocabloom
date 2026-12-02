// Expression meanings Hamit rewrote (tools/own_dict/review/apply_expr_senses.py).
// His list replaced the AI drafts in own_expr. Until the reader is ready for
// them they are not in reviewVerified, so the app still treats them as drafts:
// the reading behaviour stays as it was, only the draft text is his.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:kelime_okur/data/review_verified.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late DictDb d;
  setUpAll(() {
    d = DictDb();
    d.db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
    d.load();
  });

  List<Map<String, dynamic>> senses(String phrase, String cat) => [
        for (final s in jsonDecode(d.db.select('SELECT senses FROM own_expr WHERE phrase = ? AND cat = ?', [phrase, cat]).first.columnAt(0) as String) as List)
          (s as Map).cast<String, dynamic>()
      ];

  test("the old drafts are hidden and Hamit's list follows them", () {
    final s = senses('be after', 'phrasal_verbs');
    expect(s.where((x) => x['rej'] == 1), isNotEmpty);
    final mine = s.where((x) => x['rv'] == 1).toList();
    expect(mine.map((x) => x['tr']), contains('peşinde olmak, niyetinde olmak'));
    expect(mine.every((x) => (x['ex'] as String).isNotEmpty), isTrue);
  });

  test("a meaning a user contributed stays next to Hamit's list", () {
    final s = senses('all ears', 'idioms');
    expect(s.where((x) => x['src'] == 'storilex' && x['rej'] != 1), isNotEmpty);
    expect(s.where((x) => x['rv'] == 1), isNotEmpty);
  });

  test('not yet counted as checked: the reader keeps its behaviour, the draft text is his', () {
    expect(reviewVerified.keys.where((k) => k.startsWith('e:')), isEmpty);
    final e = d.exprs.firstWhere((e) => e.phrase == 'be after' && e.cat == 'phrasal_verbs');
    expect(e.trDraft, contains('peşinde olmak, niyetinde olmak'));
  });
}
