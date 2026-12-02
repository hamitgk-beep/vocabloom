// Capitalised headwords with a row of their own ("China" is Çin, "china"
// porselen; "ID", "God"), from Hamit's reviewed lists
// (tools/own_dict/review/apply_new_senses.py creates the rows).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/ai/key_ai.dart';
import 'package:kelime_okur/app_state.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:kelime_okur/data/user_db.dart';
import 'package:kelime_okur/nlp/context_sense.dart';
import 'package:kelime_okur/nlp/text.dart';
import 'package:kelime_okur/ui/hover_meaning.dart';
import 'package:kelime_okur/ui/theme.dart';
import 'package:kelime_okur/ui/word_sheet.dart';
import 'package:sqlite3/sqlite3.dart';

late AppState app;

WordContext ctxFor(String sentence, String word) {
  final toks = tokenize(sentence);
  final idx = toks.indexWhere((t) => t.lower == word);
  final ms = app.dict.matcher.match(toks).where((m) => m.tokens.contains(idx)).toList();
  return WordContext(sentence, toks, idx, ms, null, 1, 'Test book', paraId: 7);
}

Future<void> pumpPanel(WidgetTester tester, Widget panel) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(MaterialApp(key: UniqueKey(), theme: buildTheme(Brightness.light), home: Scaffold(body: panel)));
  await tester.pump();
}

void main() {
  setUpAll(() {
    final d = DictDb();
    d.db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
    d.load();
    final u = UserDb.open(Directory.systemTemp.createTempSync('vocabloom_caps'));
    app = AppState(d, u)..localAi = KeyAi(u);
  });

  test('the capitalised rows keep Hamit\'s meanings; the lower-case rows are unchanged', () {
    final d = app.dict;
    expect(d.ownSenses('China').first.tr, 'Çin');
    expect(d.ownSenses('china').first.tr, startsWith('porselen'));
    expect(d.ownSenses('God').first.tr, startsWith('Tanrı'));
    expect(d.ownSenses('ID').first.tr, startsWith('kimlik'));
    expect(d.draftSenses('China'), isEmpty);
    expect(d.capitalRows('china'), ['China']);
    expect(d.capitalRows('table'), isEmpty);
  });

  test('which written word stands for the capitalised row', () {
    final d = app.dict;
    expect(d.capitalEntry('China'), 'China');
    expect(d.capitalEntry("China's"), 'China');
    expect(d.capitalEntry('china'), isNull);
    expect(d.capitalEntry('CHINA'), isNull);
    // At the start of a sentence a capital may only open it ("March came early")...
    expect(d.capitalEntry('March', opensSentence: true), isNull);
    // ...but an abbreviation in capitals is one there too.
    expect(d.capitalEntry('ID', opensSentence: true), 'ID');
  });

  test('the hover bubble reads "China" in a sentence as Çin', () {
    const s = 'We flew to China last year.';
    final toks = tokenize(s);
    final h = hoverMeaning(app, toks, const [], toks.indexWhere((t) => t.text == 'China'), text: s);
    expect(h?.head, 'China');
    expect(h?.tr, 'Çin');
    const t = 'She keeps the china in a cabinet.';
    final toks2 = tokenize(t);
    expect(hoverMeaning(app, toks2, const [], toks2.indexWhere((x) => x.text == 'china'), text: t)?.tr, startsWith('porselen'));
  });

  test('the context engine reads a lower-case "china" as porcelain, never as the country', () {
    for (final s in ['She keeps the china in a cabinet.', 'We used the good china for the guests.']) {
      final r = app.senses.resolve(SenseQuery.find(app.dict, s, 'china'));
      expect(r.best?.tr.first, isNot(contains('Çin')), reason: s);
      expect(r.ranked.any((c) => c.tr.any((t) => t.contains('Cumhuriyeti'))), isFalse, reason: s);
    }
    // A word with only a name's sense keeps it ("Mars" has no lower-case sense to fall back on).
    final m = app.senses.resolve(SenseQuery.find(app.dict, 'They talked about mars all night.', 'mars'));
    expect(m.ranked, isNotEmpty);
  });

  testWidgets('word panel: "China" in a sentence opens Çin, with "china" under another spelling', (tester) async {
    await pumpPanel(tester, WordPanel(app: app, surface: 'China', ctx: ctxFor('We flew to China last year.', 'china')));
    expect(find.text('Çin'), findsWidgets);
    await tester.scrollUntilVisible(find.text('BAŞKA YAZILIŞLA'), 300);
    expect(find.text('china'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('word panel: "china" lists "China" under another spelling', (tester) async {
    await pumpPanel(tester, WordPanel(app: app, surface: 'china', ctx: ctxFor('She keeps the china in a cabinet.', 'china')));
    expect(find.textContaining('porselen'), findsWidgets);
    await tester.scrollUntilVisible(find.text('BAŞKA YAZILIŞLA'), 300);
    expect(find.text('China'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
