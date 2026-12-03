// Reader filter audit: every highlight each reader filter shows, in a set of bundled library books, exactly as the
// reader decides it (ParaAnalysis.expressionsAt for the expression filters, ParaAnalysis.grammar for the grammar
// filters). Opens assets/dict.db read-only; writes only FILTER_AUDIT_OUT (JSONL, one line per highlight).
//   FILTER_AUDIT_OUT=/tmp/hl.jsonl [FILTER_AUDIT_BOOKS=pg-1825,pg-55] flutter test tools/filter_audit/dump_filters_test.dart
//
// Each line: {book, cat, key, words, sentence, cross}. `key` is the expression or grammar structure, `words` the
// highlighted words, `cross` true when the highlight takes words from two sentences (always a bug).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/ai/key_ai.dart';
import 'package:kelime_okur/app_state.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:kelime_okur/data/user_db.dart';
import 'package:kelime_okur/import/importers.dart';
import 'package:kelime_okur/nlp/text.dart';
import 'package:kelime_okur/nlp/verified_readings.dart';
import 'package:kelime_okur/ui/paragraph_view.dart';
import 'package:sqlite3/sqlite3.dart';

/// The books audited by default: one per series and level, from A2 to B2.
const defaultBooks = [
  'pg-1825', // The Adventures of Reddy Fox (B1), the book of the report
  'pg-5844', // The Adventures of Johnny Chuck (B1)
  'pg-15281', // Uncle Wiggily's Adventures (A2)
  'pg-55', // The Wonderful Wizard of Oz (B1)
  'pg-500', // The Adventures of Pinocchio (B1)
  'pg-11', // Alice's Adventures in Wonderland (B2)
  'pg-46', // A Christmas Carol (B2)
  'pg-271', // Black Beauty (B2)
  'pg-120', // Treasure Island (B2)
  'pg-113', // The Secret Garden (B2)
  'pg-74', // The Adventures of Tom Sawyer (B2)
  'pg-215', // The Call of the Wild (B2)
];

void main() {
  final outPath = Platform.environment['FILTER_AUDIT_OUT'];
  if (outPath == null) return;
  final withLit = Platform.environment['FILTER_AUDIT_LIT'] != null;
  final books = Platform.environment['FILTER_AUDIT_BOOKS']?.split(',') ?? defaultBooks;
  test('dump reader filter highlights', () async {
    final d = DictDb()..db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
    d.load();
    final u = UserDb.open(Directory.systemTemp.createTempSync('vocabloom_filters'));
    final app = AppState(d, u)..localAi = KeyAi(u);
    app.senses.verified = VerifiedReadings.fromBytes(File(VerifiedReadings.asset).readAsBytesSync());
    app.enabledCats = allCategories.map((c) => c.id).toSet();
    final catalog = (jsonDecode(File('assets/library/catalog.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
    final out = File(outPath).openWrite();
    for (final id in books) {
      final it = catalog.firstWhere((x) => x['id'] == id);
      final book = importLibraryMarkdown(utf8.decode(gzip.decode(File('library/books/$id.md.gz').readAsBytesSync())), it['title'] as String, it['author'] as String?, it['level'] as String);
      var n = 0;
      for (final ch in book.chapters) {
        for (final (kind, text) in ch.paragraphs) {
          if (kind == 'i') continue;
          final a = analyze(app, text);
          if (a.tokens.isEmpty) continue;
          final sentOf = [for (var i = 0; i < a.tokens.length; i++) sentenceAt(text, a.tokens, i, ranges: a.sentences).index];
          void emit(String cat, String key, List<int> idx, {bool? lit}) {
            final s = sentenceAt(text, a.tokens, idx.first, ranges: a.sentences);
            final cross = idx.map((i) => sentOf[i]).toSet().length > 1;
            final r = a.sentences[s.index];
            final base = cross ? 0 : r.$1 + (text.substring(r.$1, r.$2).length - text.substring(r.$1, r.$2).trimLeft().length);
            out.writeln(jsonEncode({
              'book': id, 'cat': cat, 'key': key,
              'words': [for (final i in idx) a.tokens[i].text].join(' '),
              'sentence': cross ? text : s.text,
              'cross': cross,
              'lit': ?lit,
              // where the highlighted words are in `sentence`
              'spans': [for (final i in idx) [a.tokens[i].start - base, a.tokens[i].end - base]],
              // punctuation between the highlighted words ("Oh, my": ","), to find highlights across a clause
              'gaps': [
                for (var k = 1; k < idx.length; k++)
                  text.substring(a.tokens[idx[k - 1]].end, a.tokens[idx[k]].start).replaceAll(RegExp(r"[\sA-Za-z'’-]"), ''),
              ].where((g) => g.isNotEmpty).toList(),
            }));
            n++;
          }

          final shown = <Match>{};
          for (var i = 0; i < a.tokens.length; i++) {
            shown.addAll(a.expressionsAt(app, i));
          }
          for (final m in a.matches) {
            if (!shown.contains(m)) continue;
            // FILTER_AUDIT_LIT: also ask the panel's literal check (only used for phrasal verbs today)
            bool? lit;
            if (withLit && m.expr.cat != 'phrasal_verbs' && m.tokens.length > 1) {
              final s = sentenceAt(text, a.tokens, m.tokens.first, ranges: a.sentences);
              final idx = [for (final x in m.tokens) x - s.first];
              lit = app.senses.isLiteral(m.expr, s.tokens, idx, sentence: s.text, prev: s.prev, next: s.next);
            }
            emit(m.expr.cat, m.expr.phrase, m.tokens, lit: lit);
          }
          for (final g in a.grammar(app)) {
            emit(g.cat, g.key, g.tokens);
          }
        }
      }
      stdout.writeln('filter audit: $id ${it['title']}: $n highlights');
    }
    await out.close();
  }, timeout: const Timeout(Duration(hours: 2)));
}
