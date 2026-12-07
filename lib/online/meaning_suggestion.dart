/// A learner's suggestion of a Turkish meaning for the shared dictionary.
///
/// Like [missingReportUrl], the app only opens a ready-filled GitHub issue:
/// nothing is sent unless the learner sees and submits it. Only the word, the
/// suggested Turkish and the dictionary's English definition go in it: no book
/// text, no personal data. A suggestion is never added to the dictionary
/// without a person checking it first.
library;

import 'missing_report.dart' show missingRepo, missingLabel;

const suggestionTitle = '[anlam-önerisi]';

String meaningSuggestionBody({required String word, required String tr, String? en, bool fromAi = false}) {
  String one(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
  final b = StringBuffer('Bir kullanıcının sözlüğe önerdiği Türkçe anlam (kontrol edilmeden eklenmez):\n\n');
  b.writeln('- Kelime: ${one(word)}');
  b.writeln('- Önerilen Türkçe: ${one(tr)}');
  if (en != null && one(en).isNotEmpty) {
    final g = one(en);
    b.writeln('- İngilizce tanım (sözlükten): ${g.length > 200 ? '${g.substring(0, 200)}…' : g}');
  }
  b.writeln('- Kaynak: ${fromAi ? 'yapay zekâ cevabı, kullanıcı onayladı' : 'kullanıcı'}');
  return b.toString();
}

Uri meaningSuggestionUrl({required String word, required String tr, String? en, bool fromAi = false}) =>
    Uri.https('github.com', '/$missingRepo/issues/new', {
      'title': '$suggestionTitle ${word.trim()}',
      'labels': missingLabel,
      'body': meaningSuggestionBody(word: word, tr: tr, en: en, fromAi: fromAi),
    });
