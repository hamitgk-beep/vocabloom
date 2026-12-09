// The Grammar tab shows only the English lessons (the Turkish lessons for
// learners of Turkish are no longer part of the app) and scrolls down to the
// last one.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/ai/grammar_practice.dart';
import 'package:kelime_okur/ai/key_ai.dart';
import 'package:kelime_okur/app_state.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:kelime_okur/data/user_db.dart';
import 'package:kelime_okur/l10n.dart';
import 'package:kelime_okur/ui/grammar/grammar_page.dart';
import 'package:kelime_okur/ui/theme.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  group('Grammar tab', () {
    late AppState app;
    setUpAll(() {
      final d = DictDb();
      d.db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
      d.load();
      final u = UserDb.open(Directory.systemTemp.createTempSync('vb_grtr'));
      app = AppState(d, u)..localAi = KeyAi(u);
    });
    tearDown(() => uiEnglish = false);

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        locale: uiLocale,
        supportedLocales: uiLocales,
        localizationsDelegates: uiLocalizationsDelegates,
        theme: buildTheme(Brightness.light),
        home: GrammarPage(app: app),
      ));
      for (var i = 0; i < 20 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
    }

    testWidgets('only English lessons, down to the last one', (tester) async {
      await pump(tester);
      expect(find.textContaining('translate English sentences into Turkish'), findsNothing);
      final en = topicsByLevel(await tester.runAsync(loadGrammarTopics) ?? const []);
      expect(en, isNotEmpty);
      expect(en.any((t) => t.target == 'tr'), isFalse);
      // The last category on the page holds its last topic.
      final lastCat = grammarCategories.keys.lastWhere((c) => en.any((t) => t.category == c));
      final last = en.lastWhere((t) => t.category == lastCat);
      await tester.scrollUntilVisible(find.text(last.titleTr), 400, scrollable: find.byType(Scrollable).first, maxScrolls: 200);
      expect(find.text(last.titleTr), findsOneWidget);
    });
  });
}
