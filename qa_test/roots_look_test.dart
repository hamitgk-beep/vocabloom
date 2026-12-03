// Word roots screens: Dictionary entry, root list, one root, the word panel's
// root card and the practice.
//
// Run:  flutter test qa_test/roots_look_test.dart   (writes qa-report/roots/*.png)
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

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

import 'picture_book_test.dart' show loadFonts;

final outDir = Directory('${Platform.environment['QA_OUT'] ?? 'qa-report'}/roots');

Future<void> shot(WidgetTester tester, String name) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 120));
  }
  final el = find.byType(MaterialApp).evaluate().first;
  await tester.runAsync(() async {
    final img = await captureImage(el);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File('${outDir.path}/$name.png');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  late AppState app;
  setUpAll(() async {
    await loadFonts();
    final d = DictDb();
    d.db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
    d.load();
    app = AppState(d, UserDb.open(Directory.systemTemp.createTempSync('vb_roots_look')))
      ..localAi = KeyAi(UserDb.open(Directory.systemTemp.createTempSync('vb_roots_look_ai')));
    WordRoots.loaded = WordRoots.parse(File('assets/roots/roots.json').readAsStringSync());
  });

  Future<void> pump(WidgetTester tester, Brightness b, String lang, Widget home) async {
    uiEnglish = lang == 'en';
    const size = Size(412, 915);
    await tester.binding.setSurfaceSize(size);
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: uiLocale,
      supportedLocales: uiLocales,
      localizationsDelegates: uiLocalizationsDelegates,
      theme: buildTheme(b),
      home: home,
    ));
    await tester.pump();
  }

  for (final b in Brightness.values) {
    for (final lang in ['tr', 'en']) {
      final p = '${lang}_${b.name}';
      testWidgets('roots $p', (tester) async {
        await pump(tester, b, lang, DictionaryPage(app: app));
        await shot(tester, '${p}_1_sozluk');

        await pump(tester, b, lang, RootsPage(app: app, today: DateTime(2026, 12, 3)));
        await tester.pumpAndSettle();
        await shot(tester, '${p}_2_kokler');
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -520));
        await tester.pumpAndSettle();
        await shot(tester, '${p}_2b_kok_listesi');
        await pump(tester, b, lang, RootsPage(key: UniqueKey(), app: app, today: DateTime(2026, 12, 3)));
        await tester.pumpAndSettle();
        await tester.tap(find.text(lang == 'tr' ? 'Son ekler' : 'Suffixes'));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -520));
        await tester.pumpAndSettle();
        await shot(tester, '${p}_2c_son_ekler');

        await pump(tester, b, lang, RootDetailPage(app: app, root: WordRoots.loaded!.byId('port')!));
        await shot(tester, '${p}_3_kok_port');
        await pump(tester, b, lang, RootDetailPage(app: app, root: WordRoots.loaded!.byId('er', RootKind.suffix)!));
        await shot(tester, '${p}_3b_son_ek_er');

        await pump(tester, b, lang, RootPracticePage(app: app, root: WordRoots.loaded!.byId('dict')!, rnd: Random(1)));
        final st = tester.state(find.byType(RootPracticePage)) as dynamic;
        final qs = st.qs as List<RootQuestion>;
        await tester.tap(find.byKey(ValueKey('opt-${qs[0].answer}')));
        await tester.pump();
        await shot(tester, '${p}_4_oyun_dogru');
        await tester.tap(find.byKey(const ValueKey('root-next')));
        await tester.pump();
        await tester.tap(find.byKey(ValueKey('opt-${qs[1].answer}')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('root-next')));
        await tester.pump();
        // Question 3 asks the other way round: the meaning, pick the word.
        await tester.tap(find.byKey(ValueKey('opt-${qs[2].options.firstWhere((o) => o != qs[2].answer)}')));
        await tester.pump();
        await shot(tester, '${p}_4b_oyun_ters_yanlis');
      });

      testWidgets('word panel $p', (tester) async {
        for (final w in ['contradict', 'teacher']) {
          await pump(tester, b, lang, const Scaffold(body: SizedBox.expand()));
          final home = tester.element(find.byType(Scaffold));
          showWordSheet(home, app, w, lemma: w);
          await tester.pump(const Duration(milliseconds: 600));
          await tester.scrollUntilVisible(find.byKey(const ValueKey('word-root')), 250, scrollable: find.byType(Scrollable).last);
          await tester.drag(find.byType(Scrollable).last, const Offset(0, -260), warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 300));
          await shot(tester, '${p}_5_kelime_paneli_$w');
          Navigator.of(home).pop();
          await tester.pump(const Duration(milliseconds: 400));
        }
      });
    }
  }

  testWidgets('practice result', (tester) async {
    await pump(tester, Brightness.light, 'tr', RootPracticePage(app: app, root: WordRoots.loaded!.byId('spect')!, rnd: Random(2)));
    final st = tester.state(find.byType(RootPracticePage)) as dynamic;
    final qs = st.qs as List<RootQuestion>;
    for (var i = 0; i < qs.length; i++) {
      final o = i == 2 ? qs[i].options.firstWhere((o) => o != qs[i].answer) : qs[i].answer;
      await tester.ensureVisible(find.byKey(ValueKey('opt-$o')));
      await tester.tap(find.byKey(ValueKey('opt-$o')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const ValueKey('root-next')));
      await tester.tap(find.byKey(const ValueKey('root-next')));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 600));
    await shot(tester, 'tr_light_6_sonuc');
  });
}
