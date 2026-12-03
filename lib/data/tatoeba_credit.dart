/// Credit line for a Tatoeba sentence pair, shown under the example sentence:
/// "Tatoeba #1234 · alice, bora". Tatoeba's sentences are CC BY 2.0 FR (some
/// CC0), which asks for the author's name; the number is the English
/// sentence's id (tatoeba.org/sentences/show/1234). A sentence without an
/// owner has no name to give; then only the number is shown.
String tatoebaCredit(int enId, String? enUser, String? trUser) {
  final users = <String>[
    for (final u in [enUser, trUser])
      if (u != null && u.trim().isNotEmpty) u.trim(),
  ];
  final names = users.toSet().join(', ');
  return names.isEmpty ? 'Tatoeba #$enId' : 'Tatoeba #$enId · $names';
}
