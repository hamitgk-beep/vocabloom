// The word panel's root card and word family for words that are both a verb
// and a noun ("concern") and for "sentiment".
//
// Run:  flutter test qa_test/family_pos_look_test.dart   (writes qa-report/family/*.png)
import 'dart:io';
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
import 'package:kelime_okur/ui/roots_page.dart';
import 'package:kelime_okur/ui/theme.dart';
import 'package:kelime_okur/ui/word_sheet.dart';

import 'picture_book_test.dart' show loadFonts;

final outDir = Directory('${Platform.environment['QA_OUT'] ?? 'qa-report'}/family');

void main() {
  late AppState app;
  setUpAll(() async {
    await loadFonts();
    final d = DictDb();
    d.db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
    d.load();
    app = AppState(d, UserDb.open(Directory.systemTemp.createTempSync('vb_fam_look')))
      ..localAi = KeyAi(UserDb.open(Directory.systemTemp.createTempSync('vb_fam_look_ai')));
    WordRoots.loaded = WordRoots.parse(File('assets/roots/roots.json').readAsStringSync());
  });

  for (final word in ['concern', 'sentiment', 'cause']) {
    testWidgets('family $word', (tester) async {
      uiEnglish = false;
      const size = Size(412, 1600);
      await tester.binding.setSurfaceSize(size);
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: uiLocale,
        supportedLocales: uiLocales,
        localizationsDelegates: uiLocalizationsDelegates,
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 40, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(word, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, fontFamily: 'Literata')),
              const SizedBox(height: 12),
              WordRootCard(app: app, lemma: word),
              const SizedBox(height: 8),
              Text(L('Kelime ailesi', 'Word Family'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              WordFamilyView(app: app, lemma: word),
            ]),
          ),
        ),
      ));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pump(const Duration(milliseconds: 120));
      }
      await tester.runAsync(() async {
        final img = await captureImage(find.byType(MaterialApp).evaluate().first);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        final f = File('${outDir.path}/$word.png');
        f.parent.createSync(recursive: true);
        f.writeAsBytesSync(png!.buffer.asUint8List());
      });
    });
  }
}
