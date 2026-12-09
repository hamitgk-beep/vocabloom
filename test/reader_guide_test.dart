// The short guide the first time a book opens: four steps (three when learning
// Turkish, which has no filters), each shown once, "Skip" ends it, Settings
// starts it again. GUIDE_SHOTS=<folder> also saves screenshots.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/ai/key_ai.dart';
import 'package:kelime_okur/app_state.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:kelime_okur/data/user_db.dart';
import 'package:kelime_okur/l10n.dart';
import 'package:kelime_okur/ui/reader_guide.dart';
import 'package:kelime_okur/ui/reader_page.dart';
import 'package:kelime_okur/ui/settings_page.dart';
import 'package:kelime_okur/ui/theme.dart';
import 'package:sqlite3/sqlite3.dart';

final shots = Platform.environment['GUIDE_SHOTS'];

Future<void> loadFonts() async {
  Future<void> family(String name, List<String> files) async {
    final l = FontLoader(name);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  }

  final fonts = Directory('assets/fonts').listSync().whereType<File>().map((f) => f.path).toList();
  await family('Inter', fonts.where((f) => f.contains('Inter')).toList());
  await family('Literata', fonts.where((f) => f.contains('Literata')).toList());
  final icons = File('${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) await family('MaterialIcons', [icons.path]);
}

void main() {
  late DictDb dict;
  setUpAll(() {
    dict = DictDb();
    dict.db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
    dict.load();
  });
  tearDown(() => uiEnglish = false);

  AppState open() {
    final u = UserDb.open(Directory.systemTemp.createTempSync('vb_guide'));
    return AppState(dict, u)..localAi = KeyAi(u);
  }

  Book addBook(AppState app) {
    app.user.insertBook(ImportedBook('The Garden', 'A. Writer', 'epub', [
      ImportedChapter('Chapter 1', [for (var i = 0; i < 5; i++) ('p', 'The rain fell softly on the garden, paragraph ${i + 1}.')]),
    ], null));
    return app.user.books().single;
  }

  Future<void> openBook(WidgetTester tester, AppState app, Book b) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), home: ReaderPage(app: app, book: b)));
    await tester.pump();
  }

  Future<void> closeBook(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  test('four steps, three without filters, in both languages', () {
    expect([for (final s in ReaderGuide.steps(filters: true)) s.title], ['Kelimeye dokun', 'Cümleye uzun bas', 'Filtreler', 'Öğreneceklerine ekle']);
    expect([for (final s in ReaderGuide.steps(filters: false)) s.title], ['Kelimeye dokun', 'Cümleye uzun bas', 'Öğreneceklerine ekle']);
    uiEnglish = true;
    expect([for (final s in ReaderGuide.steps(filters: true)) s.title], ['Tap a word', 'Long-press a sentence', 'Filters', 'Add it to To learn']);
  });

  testWidgets('first book: steps once each, then never again', (tester) async {
    final app = open();
    final b = addBook(app);
    await openBook(tester, app, b);
    expect(find.byKey(const ValueKey('reader-guide')), findsOneWidget);
    expect(find.text('Kelimeye dokun'), findsOneWidget);
    expect(find.text('1 / 4'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reader-guide-next')));
    await tester.pump();
    expect(find.text('Cümleye uzun bas'), findsOneWidget);

    // Closing the book halfway goes on from the next step, not the first.
    await closeBook(tester);
    await openBook(tester, app, b);
    expect(find.text('Cümleye uzun bas'), findsOneWidget);
    expect(find.text('2 / 4'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reader-guide-next')));
    await tester.pump();
    expect(find.text('Filtreler'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('reader-guide-next')));
    await tester.pump();
    expect(find.text('Öğreneceklerine ekle'), findsOneWidget);
    expect(find.text('Tamam'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reader-guide-next')));
    await tester.pump();
    expect(find.byKey(const ValueKey('reader-guide')), findsNothing);

    await closeBook(tester);
    await openBook(tester, app, b);
    expect(find.byKey(const ValueKey('reader-guide')), findsNothing);
  });

  testWidgets('"Geç" ends the guide; Settings starts it again', (tester) async {
    final app = open();
    final b = addBook(app);
    await openBook(tester, app, b);
    await tester.tap(find.byKey(const ValueKey('reader-guide-skip')));
    await tester.pump();
    expect(find.byKey(const ValueKey('reader-guide')), findsNothing);
    expect(ReaderGuide.nextStep(app.user, filters: true), isNull);

    await closeBook(tester);
    tester.view.physicalSize = const Size(393 * 2, 1600 * 2);
    tester.view.devicePixelRatio = 2;
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), home: SettingsPage(app: app)));
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('settings-reader-guide')), 200);
    expect(find.text('Okuma rehberi'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-reader-guide')));
    await tester.pump();
    expect(find.text('Bir kitap açtığında rehber yeniden çıkacak.'), findsOneWidget);
    expect(ReaderGuide.nextStep(app.user, filters: true), 0);

    await closeBook(tester);
    await openBook(tester, app, b);
    expect(find.text('Kelimeye dokun'), findsOneWidget);
  });

  testWidgets('the book can be used while the guide is open', (tester) async {
    final app = open();
    final b = addBook(app);
    await openBook(tester, app, b);
    expect(find.byKey(const ValueKey('reader-guide')), findsOneWidget);
    // The paragraphs below the guide are still on screen and tappable.
    expect(find.textContaining('paragraph 5', findRichText: true), findsOneWidget);
  });

  testWidgets('screenshots', (tester) async {
    await tester.runAsync(loadFonts);
    // Real shadows in the pictures (tests draw them as solid black otherwise).
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    const text = [
      'Mary looked up at the sky. The clouds were moving fast, and the wind was cold on her face.',
      'She had made up her mind to find the secret garden before the winter came.',
      'Every morning she ran through the paths, looking for a door in the old wall.',
      'At last, under the ivy, her hand touched something hard and round.',
    ];
    Future<void> shot(String name, {bool en = false, bool dark = false, Size size = const Size(393, 852), int next = 0}) async {
      final app = open()..setAppLanguage(en ? 'en' : 'tr');
      if (dark) app.setTheme(ThemeMode.dark);
      app.user.insertBook(ImportedBook('The Secret Garden', 'F. H. Burnett', 'epub', [
        ImportedChapter('Chapter 1', [for (final t in text) ('p', t)]),
      ], null));
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      await tester.pumpWidget(MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          locale: uiLocale,
          supportedLocales: uiLocales,
          localizationsDelegates: uiLocalizationsDelegates,
          theme: buildTheme(dark ? Brightness.dark : Brightness.light),
          home: ReaderPage(app: app, book: app.user.books().single)));
      await tester.pump();
      for (var i = 0; i < next; i++) {
        await tester.tap(find.byKey(const ValueKey('reader-guide-next')));
        await tester.pump();
      }
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.runAsync(() async {
        final img = await captureImage(find.byType(MaterialApp).evaluate().first);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/$name.png')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });
      await tester.pumpWidget(const SizedBox());
    }

    addTearDown(tester.view.reset);
    await shot('tr_guide_1_word');
    await shot('tr_guide_2_sentence', next: 1);
    await shot('tr_guide_3_filters', next: 2);
    await shot('tr_guide_4_learn', next: 3);
    await shot('en_guide_1_word_dark', en: true, dark: true);
    await shot('tr_guide_3_filters_desktop', size: const Size(1280, 800), next: 2);
  }, skip: shots == null);
}
