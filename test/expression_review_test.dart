// Expression meanings Hamit rewrote (tools/own_dict/review/apply_expr_senses.py).
// His list replaced the AI drafts in own_expr. They are in reviewVerified, and the
// app shows them as checked extra meanings after the built-in one (Hamit's
// choice); the reader still weighs them after it, so its decisions do not change.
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

  test("counted as checked, but kept after the built-in meaning; the reader weighs them as before", () {
    final keys = reviewVerified.keys.where((k) => k.startsWith('e:')).toList();
    expect(keys.length, 13215);
    // Without a built-in meaning his senses are the meaning, without the draft label.
    final after = d.exprs.firstWhere((e) => e.phrase == 'be after' && e.cat == 'phrasal_verbs');
    expect(after.trDraft, contains('peşinde olmak, niyetinde olmak'));
    expect(after.trDraftChecked, isTrue);
    expect(after.trShownIsDraft, isFalse);
    // With one, the built-in meaning and its warning stay first.
    final cls = d.exprs.firstWhere((e) => e.phrase == 'class' && e.cat == 'false_friends');
    expect(cls.tr, contains('≠ klas'));
    expect(cls.trShownIsDraft, isFalse);
    // The panel reads them marked "checked"; the reader still gets them as "xd:" senses.
    final js = jsonDecode(d.exprDraftDetail('be after', 'phrasal_verbs')!) as List;
    expect(js, isNotEmpty);
    expect(js.every((x) => (x as Map)['checked'] == true), isTrue);
  });

  test("an expression with a user's meaning also shows Hamit's checked senses", () {
    final js = jsonDecode(d.exprDraftDetail('all ears', 'idioms') ?? '[]') as List;
    expect(js.where((x) => (x as Map)['checked'] == true), isNotEmpty);
  });
}
