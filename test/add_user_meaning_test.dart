// "Sözlüğüme ekle" under the AI answer for a word without Turkish: the
// learner checks the Turkish, it is kept in their own dictionary on this
// device, shown as theirs next time and can be removed. The shared dictionary
// is never changed; a suggestion for it only fills a GitHub issue.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/ai/key_ai.dart';
import 'package:kelime_okur/app_state.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:kelime_okur/data/user_db.dart';
import 'package:kelime_okur/nlp/text.dart';
import 'package:kelime_okur/online/meaning_suggestion.dart';
import 'package:kelime_okur/ui/ai/add_meaning.dart';
import 'package:kelime_okur/ui/theme.dart';
import 'package:kelime_okur/ui/word_sheet.dart';
import 'package:sqlite3/sqlite3.dart';

class FakeAi extends KeyAi {
  FakeAi(super.db, [this.answer = '**Türkçesi:** yer şekli, yeryüzü şekli\n**Açıklama:** Dağ, vadi gibi doğal şekiller.']);
  final String answer;

  @override
  String? get activeId => 'key';

  @override
  Stream<String> generate(String system, List<(String, String)> messages, {int maxTokens = 512, double temperature = 0.3}) async* {
    yield answer;
  }
}

const unknown = 'glorpform';

void main() {
  group('aiTurkishMeaning', () {
    test('same line', () => expect(aiTurkishMeaning('**Türkçesi:** yer şekli, yeryüzü şekli\n**Açıklama:** x'), 'yer şekli, yeryüzü şekli'));
    test('next line', () => expect(aiTurkishMeaning('**Türkçesi:**\n- yer şekli.\n**Açıklama:** x'), 'yer şekli'));
    test('meaning in a sentence', () => expect(aiTurkishMeaning('**Bu cümlede:** yer şekilleri, yeryüzü şekilleri\n\n**Neden:** x'), 'yer şekilleri, yeryüzü şekilleri'));
    test('none', () => expect(aiTurkishMeaning('Bilmiyorum.'), isNull));
  });

  test('suggestion issue holds only the word, Turkish and definition', () {
    final u = meaningSuggestionUrl(word: 'landform', tr: 'yer şekli', en: 'the shape of the land', fromAi: true);
    expect(u.host, 'github.com');
    expect(u.queryParameters['title'], '[anlam-önerisi] landform');
    final body = u.queryParameters['body']!;
    expect(body, contains('Önerilen Türkçe: yer şekli'));
    expect(body, contains('the shape of the land'));
    expect(body, contains('kontrol edilmeden eklenmez'));
  });

  group('word panel', () {
    late Directory dir;
    late AppState app;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('storilex_user_meaning');
      final d = DictDb();
      d.db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
      d.load();
      app = AppState(d, UserDb.open(dir));
    });

    tearDown(() => dir.deleteSync(recursive: true));

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390 * 2, 1600 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), home: Scaffold(body: WordPanel(app: app, surface: unknown))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('add the AI meaning, see it as the learner\'s, remove it', (tester) async {
      app.localAi = FakeAi(app.user);
      await pump(tester);
      expect(find.byKey(const ValueKey('add-meaning')), findsNothing, reason: 'no button before an answer');
      await tester.tap(find.text('Yapay zekâ ile açıkla').hitTestable().first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byKey(const ValueKey('add-meaning')));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byKey(const ValueKey('add-meaning-field')));
      expect(field.controller!.text, 'yer şekli, yeryüzü şekli');
      await tester.enterText(find.byKey(const ValueKey('add-meaning-field')), 'yer şekli');
      await tester.tap(find.byKey(const ValueKey('add-meaning-save')));
      await tester.pumpAndSettle();

      final m = app.user.userMeaning(unknown)!;
      expect(m.tr, 'yer şekli');
      expect(m.source, 'ai');
      expect(app.dict.lookup(unknown).isEmpty, isTrue, reason: 'the shared dictionary is not changed');
      expect(find.byKey(const ValueKey('user-meaning-box')), findsOneWidget);
      expect(find.textContaining('Senin eklediğin anlam'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('user-meaning-remove')));
      await tester.pumpAndSettle();
      expect(app.user.userMeaning(unknown), isNull);
      expect(find.byKey(const ValueKey('user-meaning-box')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a saved meaning shows without an AI service', (tester) async {
      app.user.saveUserMeaning(unknown, 'yer şekli');
      await pump(tester);
      expect(find.byKey(const ValueKey('user-meaning-box')), findsOneWidget);
      expect(find.text('yer şekli'), findsOneWidget);
    });

    testWidgets('"Yapay zekâya sor" in a sentence: add its meaning, shown above the card', (tester) async {
      const sentence = 'The scientists wanted to find out what kinds of new landforms there might be, as well.';
      final toks = tokenize(sentence);
      final idx = toks.indexWhere((t) => t.lower == 'landforms');
      final ms = app.dict.matcher.match(toks).where((m) => m.tokens.contains(idx)).toList();
      final ctx = WordContext(sentence, toks, idx, ms, null, 1, 'Test book', paraId: 7);
      app.localAi = FakeAi(app.user, '**Bu cümlede:** yer şekilleri, yeryüzü şekilleri\n\n**Neden:** x');
      tester.view.physicalSize = const Size(390 * 2, 2400 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), home: Scaffold(body: WordPanel(app: app, surface: 'landforms', ctx: ctx))));
      await tester.pump();
      final ask = find.byKey(const ValueKey('ctx-sense-ai'));
      expect(ask, findsOneWidget, reason: 'the sentence card with "Yapay zekâya sor", as in the screenshot');
      await tester.ensureVisible(ask);
      await tester.tap(ask);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.ensureVisible(find.byKey(const ValueKey('add-meaning')));
      await tester.tap(find.byKey(const ValueKey('add-meaning')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const ValueKey('add-meaning-field'))).controller!.text,
          'yer şekilleri, yeryüzü şekilleri');
      await tester.tap(find.byKey(const ValueKey('add-meaning-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('user-meaning-box')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
