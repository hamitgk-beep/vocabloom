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

  testWidgets('a root met in another form names all its forms ("con·cern": cert / cern / cret)', (tester) async {
    await pump(tester, const Scaffold(body: SizedBox.expand()));
    final home = tester.element(find.byType(Scaffold));
    showWordSheet(home, app, 'concern', lemma: 'concern');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.scrollUntilVisible(find.byKey(const ValueKey('word-root')), 300, scrollable: find.byType(Scrollable).last);
    expect(find.text('Aynı kök (cert / cern / cret) ile kurulan başka kelimeler'), findsOneWidget);
    expect(find.text('cert ile kurulan başka kelimeler'), findsNothing);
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
    expect(find.text('Kökler ve ekler'), findsOneWidget);
    expect(find.byKey(const ValueKey('root-of-the-day')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('roots-search')), 'verdict');
    await tester.pump();
    expect(find.byKey(const ValueKey('root-dict')), findsOneWidget);
    expect(find.byKey(const ValueKey('root-port')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('root-dict')));
    await tester.pumpAndSettle();
    expect(find.text('Kök: dict'), findsOneWidget);
    expect(find.text('söylemek'), findsOneWidget);
  });

  testWidgets('the prefix and suffix tabs list affixes; an affix page explains what it does', (tester) async {
    await pump(tester, RootsPage(app: app));
    await tester.tap(find.text('Son ekler'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('root-er')), findsOneWidget);
    expect(find.byKey(const ValueKey('root-dict')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('root-er')));
    await tester.pumpAndSettle();
    expect(find.text('Son ek: -er'), findsOneWidget);
    expect(find.text('Fiile eklenir, isim yapar.'), findsOneWidget);
    // The base word's Turkish comes from the dictionary: teach = öğretmek.
    expect(find.textContaining('teach = ', findRichText: true), findsWidgets);
  });

  testWidgets('the word panel explains a word built with a suffix', (tester) async {
    await pump(tester, const Scaffold(body: SizedBox.expand()));
    final home = tester.element(find.byType(Scaffold));
    showWordSheet(home, app, 'teacher', lemma: 'teacher');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.scrollUntilVisible(find.byKey(const ValueKey('word-root')), 300, scrollable: find.byType(Scrollable).last);
    expect(find.text('EKİ'), findsOneWidget);
    expect(find.textContaining('-er = işi yapan kişi', findRichText: true), findsWidgets);
    expect(find.byKey(const ValueKey('root-open-er')), findsOneWidget);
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
      await tester.ensureVisible(find.byKey(ValueKey('opt-$pick')));
      await tester.tap(find.byKey(ValueKey('opt-$pick')));
      await tester.pump();
      if (i == 0) expect(find.text('Bu sefer olmadı. Parçalara bak:'), findsOneWidget);
      if (i == 2) expect(find.text('Seri 2'), findsOneWidget);
      // The list builds lazily: a long explanation can push "Next" out of it.
      await tester.scrollUntilVisible(find.byKey(const ValueKey('root-next')), 200, scrollable: find.byType(Scrollable).first);
      // Built is not yet on screen when the explanation is long: bring it all in.
      await tester.ensureVisible(find.byKey(const ValueKey('root-next')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('root-next')));
      await tester.pump();
    }
    expect(find.text('$total sorudan ${total - 1} doğru'), findsOneWidget);
    expect(find.text('Çok iyi!'), findsOneWidget);
    expect(rootStars(app, root), 2);
    final first = ((tester.state(find.byType(RootPracticePage)) as dynamic).qs as List<RootQuestion>).first.word.word;
    await tester.ensureVisible(find.byKey(const ValueKey('root-save-missed')));
    await tester.tap(find.byKey(const ValueKey('root-save-missed')));
    await tester.pump();
    expect(app.user.statuses[first], WordStatus.learning);
  });

  test('every question has four different options with the answer among them, both ways', () {
    final roots = WordRoots.loaded!;
    for (final r in roots.all) {
      final qs = rootQuestions([r], roots.all, (w) => rootWordMeaning(app, w), rnd: Random(3));
      expect(qs, isNotEmpty, reason: r.id);
      for (final q in qs) {
        expect(q.options.toSet().length, 4, reason: '${r.id}: ${q.word.word}');
        expect(q.options, contains(q.answer));
        if (!q.toMeaning) expect(q.answer, q.word.word);
      }
      if (qs.length >= 3) expect(qs.where((q) => !q.toMeaning), isNotEmpty, reason: r.id);
    }
  });

  test('a mixed game takes words from every root in the pool', () {
    final roots = WordRoots.loaded!;
    final qs = rootQuestions(roots.prefixes, roots.all, (w) => rootWordMeaning(app, w), rnd: Random(5));
    expect(qs, hasLength(8));
    expect(qs.map((q) => q.root.id).toSet().length, greaterThan(3));
  });

  test('stars: all right 3, 70 % 2, 40 % 1', () {
    expect(starsFor(8, 8), 3);
    expect(starsFor(7, 8), 2);
    expect(starsFor(4, 8), 1);
    expect(starsFor(2, 8), 0);
  });
}
