// Microsoft Store screenshots: the Windows layout at 1920x1080, Turkish and
// English. Uses the free library's own books and pictures from library/.
//
// Run:  flutter test tools/store/store_shots_test.dart   (writes store-shots/<lang>/*.png)
//
// With OPUS_MT_DIR (the offline translation model) and ORT_LIB_DIR (a folder
// with libonnxruntime) set, sentences show their Turkish from the real
// offline model, as for a learner who downloaded it.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'package:kelime_okur/ai/key_ai.dart';
import 'package:kelime_okur/app_state.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:kelime_okur/data/free_library.dart';
import 'package:kelime_okur/data/user_db.dart';
import 'package:kelime_okur/l10n.dart';
import 'package:kelime_okur/main.dart';
import 'package:kelime_okur/mt/offline_mt.dart';
import 'package:kelime_okur/mt/opus_mt.dart';
import 'package:kelime_okur/ui/paragraph_view.dart';
import 'package:kelime_okur/ui/reader_page.dart';
import 'package:kelime_okur/ui/review_page.dart';
import 'package:kelime_okur/ui/sentence_sheet.dart';
import 'package:kelime_okur/ui/theme.dart';
import 'package:kelime_okur/ui/word_sheet.dart';

import '../../qa_test/picture_book_test.dart' show loadFonts;

const size = Size(1920, 1080);
final filterBook = Platform.environment['FILTER_BOOK'] ?? 'pg-236';
final outRoot = Platform.environment['STORE_OUT'] ?? 'store-shots';

Widget shell(Widget home, Brightness b) => MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      locale: uiLocale,
      supportedLocales: uiLocales,
      localizationsDelegates: uiLocalizationsDelegates,
      theme: buildTheme(b),
      home: home,
    );

Future<void> settle(WidgetTester tester, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<void> shot(WidgetTester tester, String lang, String name, {bool wait = true}) async {
  if (wait) await settle(tester);
  final el = find.byType(MaterialApp).evaluate().first;
  await tester.runAsync(() async {
    final img = await captureImage(el);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File('$outRoot/$lang/$name.png');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  late AppState app;
  final books = <String, Book>{};
  setUpAll(() async {
    await loadFonts();
    final d = DictDb();
    d.db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
    d.load();
    app = AppState(d, UserDb.open(Directory.systemTemp.createTempSync('store_shots')))
      ..localAi = KeyAi(UserDb.open(Directory.systemTemp.createTempSync('store_shots_ai')));
    final mtDir = Platform.environment['OPUS_MT_DIR'];
    if (mtDir != null) {
      final model = OpusMtModel.load(mtDir, threads: 4, libDir: Platform.environment['ORT_LIB_DIR']);
      OfflineMt.debugSupported = true;
      final mt = OfflineMt.instance;
      mt.debugInstalled = true;
      mt.debugEngine = (t) async => model.translate(t);
      mt.setEnabled(app.user, true);
    }
    FreeLibrary.debugBookText = (it) async => utf8decodeGz('library/books/${it.id}.md.gz');
    FreeLibrary.debugPicture = (address) async {
      final f = File('library/images/${address.substring(4)}');
      return address.startsWith('lib:') && f.existsSync() ? f.readAsBytesSync() : null;
    };
  });

  testWidgets('store screenshots', (tester) async {
    await tester.binding.setSurfaceSize(size);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final lib = (await tester.runAsync(FreeLibrary.load))!;
    for (final id in ['pg-14838', 'pg-11757', 'pg-902', 'pg-236', 'pg-120', 'pg-46', 'pg-14837', 'pg-11339']) {
      final it = lib.items.firstWhere((x) => x.id == id);
      books[id] = (await tester.runAsync(() => addLibraryItem(app.user, lib, it)))!;
    }
    final peter = books['pg-14838']!;
    // A believable week: about half an hour a day, a few books under way.
    final order = books.values.toList();
    for (var day = 0; day < 14; day++) {
      if (day == 6 || day == 11) continue;
      final b1 = order[day % 3], b2 = order[3 + day % 4];
      final when = DateTime.now().subtract(Duration(days: day));
      app.stats.addReadingSeconds(b1.id, 900 + 60 * ((day * 7) % 11), now: when);
      app.stats.addReadingSeconds(b2.id, 600 + 60 * ((day * 5) % 9), now: when);
    }
    app.stats.addReadingSeconds(peter.id, 1260);
    for (final (id, ch, para) in [('pg-236', 2, 40), ('pg-120', 5, 12), ('pg-11757', 0, 30), ('pg-902', 1, 20)]) {
      app.user.saveProgress(books[id]!.id, ch, para);
    }
    const s1 = 'Peter gave himself up for lost, and shed big tears; but his sobs were overheard by some friendly sparrows, who flew to him in great excitement, and implored him to exert himself.';
    const s2 = 'Mr. McGregor came up with a sieve, which he intended to pop upon the top of Peter; but Peter wriggled out just in time, leaving his jacket behind him.';
    const s3 = 'Peter sat down to rest; he was out of breath and trembling with fright, and he had not the least idea which way to go.';
    for (final (w, c) in [
      ('implore', s1), ('exert', s1), ('sparrow', s1), ('sieve', s2), ('wriggle', s2), ('intend', s2),
      ('tremble', s3), ('fright', s3), ('gooseberry', 'After losing them, he ran on four legs and went faster, so that I think he might have got away altogether if he had not unfortunately run into a gooseberry net, and got caught by the large buttons on his jacket.'),
    ]) {
      app.user.setWord(w, WordStatus.learning, context: c, book: peter.title);
    }
    for (final w in ['garden', 'rabbit', 'lettuce', 'radish', 'jacket']) {
      app.user.setWord(w, WordStatus.learned, book: peter.title);
    }

    Future<void> openPeter(Brightness b) async {
      await tester.pumpWidget(shell(ReaderPage(app: app, book: peter), b));
      await settle(tester, 10);
      for (var i = 0; i < 30 && find.textContaining('trembling', findRichText: true).evaluate().isEmpty; i++) {
        await tester.tap(find.widgetWithIcon(FilledButton, Icons.chevron_right).first, warnIfMissed: false);
        await settle(tester, 4);
      }
    }

    for (final lang in ['tr', 'en']) {
      uiEnglish = lang == 'en';
      final para = Para(1, 0, 'p', s3);
      final a = analyze(app, s3);
      // 1. Reading with the word panel open.
      await openPeter(Brightness.light);
      final ti = a.tokens.indexWhere((t) => t.text == 'trembling');
      showWordSheet(tester.element(find.byType(ReaderPage)), app, 'trembling', ctx: buildContext(app, para, a, ti, bookId: peter.id, bookTitle: peter.title));
      await shot(tester, lang, '01_reader_word');

      // Mouse over a word: its meaning in a small bubble, no click.
      await openPeter(Brightness.light);
      final rp = tester.renderObjectList<RenderParagraph>(find.byType(RichText)).firstWhere((r) => r.text.toPlainText().contains('trembling'));
      final at = rp.text.toPlainText().indexOf('trembling');
      final box = rp.getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + 9)).first.toRect();
      final pos = rp.localToGlobal(box.center);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(pos);
      await tester.pump(const Duration(milliseconds: 300));
      await shot(tester, lang, '10_hover');
      File('$outRoot/$lang/10_hover.json').writeAsStringSync(jsonEncode({'x': pos.dx, 'y': pos.dy}));
      await mouse.removePointer();

      // 2. Sentence analysis, night page.
      await openPeter(Brightness.dark);
      showSentenceSheet(tester.element(find.byType(ReaderPage)), app, para, a, ti, bookId: peter.id, bookTitle: peter.title);
      await shot(tester, lang, '02_sentence');

      // Filters: phrases, idioms and grammar coloured in a novel's page.
      app.user.setSetting('reader_filters_open', '1');
      app.setCats(['phrasal_verbs', 'idioms', 'collocations', 'chunks', 'similes', 'prepositional_phrases', 'g_tenses', 'g_passive'], true);
      app.user.saveProgress(books[filterBook]!.id, 0, 0);
      await tester.pumpWidget(shell(ReaderPage(app: app, book: books[filterBook]!), Brightness.light));
      await settle(tester, 8);
      // Back to the first page (the other language's run moved on), then forward.
      for (var i = 0; i < 6; i++) {
        final prev = find.widgetWithIcon(OutlinedButton, Icons.chevron_left);
        if (prev.evaluate().isEmpty) break;
        await tester.tap(prev.first, warnIfMissed: false);
        await settle(tester, 3);
      }
      for (var i = 0; i < int.parse(Platform.environment['FILTER_PAGES'] ?? '1'); i++) {
        await tester.tap(find.widgetWithIcon(FilledButton, Icons.chevron_right).first, warnIfMissed: false);
        await settle(tester, 4);
      }
      // Mouse over a phrasal verb: its meaning in the bubble.
      final pv = Platform.environment['FILTER_HOVER'] ?? 'runs about';
      final fp = tester.renderObjectList<RenderParagraph>(find.byType(RichText)).where((r) => r.text.toPlainText().contains(pv)).firstOrNull;
      final fmouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      if (fp != null) {
        final at2 = fp.text.toPlainText().indexOf(pv);
        final b2 = fp.getBoxesForSelection(TextSelection(baseOffset: at2, extentOffset: at2 + pv.split(' ').first.length)).first.toRect();
        final p2 = fp.localToGlobal(b2.center);
        await fmouse.addPointer(location: Offset.zero);
        await fmouse.moveTo(p2);
        await tester.pump(const Duration(milliseconds: 300));
        File('$outRoot/$lang/09_filters.json').writeAsStringSync(jsonEncode({'x': p2.dx, 'y': p2.dy}));
      }
      await shot(tester, lang, '09_filters', wait: fp == null);
      if (fp != null) await fmouse.removePointer();
      app.setCats(app.enabledCats.toList(), false);
      app.user.setSetting('reader_filters_open', '0');

      // 3-8. Main pages.
      for (final (tab, name, b) in [
        (0, '03_library', Brightness.dark),
        (1, '05_my_words', Brightness.light),
        (2, '04_dictionary', Brightness.light),
        (3, '07_grammar', Brightness.light),
        (4, '08_free_books', Brightness.dark),
      ]) {
        await tester.pumpWidget(shell(HomePage(app: app), b));
        await settle(tester);
        if (tab != 0) {
          await tester.tap(find.byKey(ValueKey('side-menu-$tab')));
          await settle(tester, 10);
        }
        if (tab == 2) {
          showWordSheet(tester.element(find.byType(HomePage)), app, 'run');
        }
        await shot(tester, lang, name);
      }

    }
    // Review last: answering a card changes the counts on the other pages.
    for (final lang in ['tr', 'en']) {
      uiEnglish = lang == 'en';
      // 6. Review card with the answer shown.
      await tester.pumpWidget(shell(ReviewPage(app: app, cards: app.review.due()), Brightness.light));
      await settle(tester, 10);
      // Pick the right answer, so the card shows its feedback.
      for (final (w, m) in [('implore', 'yalvarmak'), ('fright', 'korku'), ('tremble', 'titremek'), ('sieve', 'elek'),
          ('wriggle', 'kıvranmak'), ('exert', 'uygulamak'), ('sparrow', 'serçe'), ('gooseberry', 'bektaşi'), ('intend', 'niyet')]) {
        if (find.text(w).evaluate().isNotEmpty && find.textContaining(m).evaluate().isNotEmpty) {
          await tester.tap(find.textContaining(m).first);
          await tester.pump(const Duration(milliseconds: 350));
          break;
        }
      }
      await shot(tester, lang, '06_review', wait: false);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }, timeout: const Timeout(Duration(minutes: 10)));
}

String utf8decodeGz(String path) => utf8.decode(gzip.decode(File(path).readAsBytesSync()));
