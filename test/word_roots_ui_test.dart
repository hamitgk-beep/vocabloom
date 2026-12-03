// Word roots in the app: the root card of the word panel, the "Word roots"
// entry of the Dictionary tab, a root's page and its practice, whose missed
// words go to My Words (the existing review list).
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/ai/key_ai.dart';
import 'package:kelime_okur/app_state.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:kelime_okur/data/user_db.dart';
import 'package:kelime_okur/l10n.dart';
import 'package:kelime_okur/nlp/word_roots.dart';
import 'package:kelime_okur/ui/dictionary_page.dart';
import 'package:kelime_okur/ui/roots_page.dart';
import 'package:kelime_okur/ui/theme.dart';
import 'package:kelime_okur/ui/word_sheet.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late DictDb d;
  late AppState app;
  setUpAll(() {
    d = DictDb();
    d.db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
    d.load();
    WordRoots.loaded = WordRoots.parse(File('assets/roots/roots.json').readAsStringSync());
  });
  setUp(() {
    uiEnglish = false;
    final u = UserDb.open(Directory.systemTemp.createTempSync('vb_roots'));
    app = AppState(d, u)..localAi = KeyAi(u);
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), home: home));
    await tester.pump();
  }

  testWidgets('the word panel shows the root split and the root family', (tester) async {
    await pump(tester, const Scaffold(body: SizedBox.expand()));
    final home = tester.element(find.byType(Scaffold));
    showWordSheet(home, app, 'predicted', lemma: 'predict');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.scrollUntilVisible(find.byKey(const ValueKey('word-root')), 300, scrollable: find.byType(Scrollable).last);
    expect(find.text('KÖKÜ'), findsOneWidget);
    expect(find.textContaining('= söylemek', findRichText: true), findsWidgets);
    expect(find.text('contradict'), findsOneWidget);
    expect(find.byKey(const ValueKey('root-open-dict')), findsOneWidget);
  });

  testWidgets('a word with no root in the list gets no root card', (tester) async {
    await pump(tester, const Scaffold(body: SizedBox.expand()));
    final home = tester.element(find.byType(Scaffold));
    showWordSheet(home, app, 'table', lemma: 'table');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('word-root')), findsNothing);
  });

  testWidgets('Dictionary tab opens the root list, search finds a root by a word', (tester) async {
    await pump(tester, DictionaryPage(app: app));
    await tester.tap(find.byKey(const ValueKey('open-roots')));
    await tester.pumpAndSettle();
    expect(find.text('Kelime kökleri'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('roots-search')), 'verdict');
    await tester.pump();
    expect(find.byKey(const ValueKey('root-dict')), findsOneWidget);
    expect(find.byKey(const ValueKey('root-port')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('root-dict')));
    await tester.pumpAndSettle();
    expect(find.text('Kök: dict'), findsOneWidget);
    expect(find.text('söylemek'), findsOneWidget);
  });

  testWidgets('"Add to My Words" puts the root family on the review list', (tester) async {
    final root = WordRoots.loaded!.byId('aud')!;
    await pump(tester, RootDetailPage(app: app, root: root));
    await tester.tap(find.byKey(const ValueKey('root-save-all')));
    await tester.pump();
    for (final w in root.words) {
      expect(app.user.statuses[w.word], WordStatus.learning, reason: w.word);
    }
  });

  testWidgets('practice: a wrong answer is shown, and missed words go to My Words', (tester) async {
    final root = WordRoots.loaded!.byId('dict')!;
    await pump(tester, RootPracticePage(app: app, root: root, rnd: Random(1)));
    final total = min(8, root.words.length);
    for (var i = 0; i < total; i++) {
      final state = tester.state(find.byType(RootPracticePage)) as dynamic;
      final q = (state.qs as List<RootQuestion>)[i];
      // Miss the first question, get the rest right.
      final pick = i == 0 ? q.options.firstWhere((o) => o != q.answer) : q.answer;
      await tester.tap(find.text(pick).last);
      await tester.pump();
      if (i == 0) expect(find.byIcon(Icons.cancel_rounded), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('root-next')));
      await tester.pump();
    }
    expect(find.text('$total sorudan ${total - 1} doğru'), findsOneWidget);
    final first = ((tester.state(find.byType(RootPracticePage)) as dynamic).qs as List<RootQuestion>).first.word.word;
    await tester.tap(find.byKey(const ValueKey('root-save-missed')));
    await tester.pump();
    expect(app.user.statuses[first], WordStatus.learning);
  });

  test('every question has four different options with the answer among them', () {
    final roots = WordRoots.loaded!;
    for (final r in roots.roots) {
      final qs = rootQuestions(r, roots.roots, (w) => rootWordMeaning(app, w), rnd: Random(3));
      expect(qs, isNotEmpty, reason: r.id);
      for (final q in qs) {
        expect(q.options.toSet().length, 4, reason: '${r.id}: ${q.word.word}');
        expect(q.options, contains(q.answer));
      }
    }
  });
}
