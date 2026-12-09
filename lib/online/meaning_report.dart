/// "Sözlüğe ekle ve bildir": the meanings learners add to their own
/// dictionary are also reported to the developer, without an account.
///
/// Each report is one Google Form answer: the word, the Turkish the learner
/// saved, the dictionary's English definition, where the Turkish came from and
/// the app version. No book text, no sentence and nothing about the learner.
/// A report waits on the device (user_meaning.reported = 0) until it is sent,
/// so adding works offline; it goes when the app next has a connection. A
/// meaning removed before it was sent is never sent. The form's answers go
/// into the shared dictionary as AI drafts (own_word, source user_report) by
/// tools/contrib/import_reports.py, which a weekly workflow runs.
library;

import 'dart:async';

import 'package:http/http.dart' as http;

import '../data/user_db.dart';
import 'update_check.dart' show appVersion;

/// The form's answer address ("Storilex sözlük bildirimleri", Hamit, 2026-12-07).
/// Empty: reports wait on the device.
const meaningFormAction = 'https://docs.google.com/forms/d/e/1FAIpQLSeM3IXnxbKV1JiLpCq5s8kzcquv1BkLNfBgvdzNuza_cU-I8A/formResponse';

/// The form's question ids (`entry.<number>`), in the order word, Turkish,
/// English definition, source, app version.
const meaningFormFields = ['entry.1851587241', 'entry.236281106', 'entry.390142564', 'entry.132160169', 'entry.136372174'];

/// The form fields of one report.
Map<String, String> meaningReportFields(({String lemma, String tr, String? en, String source}) m,
    {List<String> fields = meaningFormFields, String version = appVersion}) {
  final values = [m.lemma, m.tr, m.en ?? '', m.source, version.isEmpty ? 'dev' : version];
  return {for (var i = 0; i < fields.length; i++) if (fields[i].isNotEmpty) fields[i]: values[i]};
}

bool _sending = false;

/// Sends the reports still waiting; returns how many went. Never throws: a
/// report that fails stays for the next try.
Future<int> sendPendingMeanings(UserDb user,
    {http.Client? client, String action = meaningFormAction, List<String> fields = meaningFormFields}) async {
  if (action.isEmpty || fields.any((f) => f.isEmpty) || _sending) return 0;
  _sending = true;
  final c = client ?? http.Client();
  var sent = 0;
  try {
    for (final m in user.pendingUserMeanings()) {
      try {
        final res = await c.post(Uri.parse(action), body: meaningReportFields(m, fields: fields)).timeout(const Duration(seconds: 20));
        if (res.statusCode >= 200 && res.statusCode < 400) {
          user.markUserMeaningReported(m.lemma);
          sent++;
        } else {
          break;
        }
      } catch (_) {
        break; // offline or the form is unreachable: try again later
      }
    }
  } finally {
    if (client == null) c.close();
    _sending = false;
  }
  return sent;
}

/// "Anlam yanlış" reports go to the same form (Hamit, 2026-12-09: "Evet,
/// kitaptaki cümleyle"): the word, the Turkish that was shown, the book's
/// sentence (in the definition column) and, as the source,
/// `wrong_meaning:<sense>:<confidence>:<engine>:<dictionary>`. No book title
/// and nothing about the learner. import_reports.py never adds these to the
/// dictionary.
const wrongMeaningSource = 'wrong_meaning';

/// The form fields of one "Anlam yanlış" report.
Map<String, String> wrongMeaningFields(
    ({String word, String sentence, String? shownTr, String? senseId, String? confidence, String dictVersion, String engineVersion}) r,
    {List<String> fields = meaningFormFields, String version = appVersion}) {
  final sentence = r.sentence.length > 600 ? '${r.sentence.substring(0, 600)}…' : r.sentence;
  final source = [wrongMeaningSource, r.senseId ?? '', r.confidence ?? '', r.engineVersion, r.dictVersion].join(':');
  final values = [r.word, r.shownTr ?? '', sentence, source, version.isEmpty ? 'dev' : version];
  return {for (var i = 0; i < fields.length; i++) if (fields[i].isNotEmpty) fields[i]: values[i]};
}

bool _sendingWrong = false;

/// Sends the "Anlam yanlış" reports still waiting; returns how many went.
/// Never throws: a report that fails stays for the next try.
Future<int> sendPendingSenseFeedback(UserDb user,
    {http.Client? client, String action = meaningFormAction, List<String> fields = meaningFormFields}) async {
  if (action.isEmpty || fields.any((f) => f.isEmpty) || _sendingWrong) return 0;
  _sendingWrong = true;
  final c = client ?? http.Client();
  var sent = 0;
  try {
    for (final r in user.pendingSenseFeedback()) {
      try {
        final res = await c
            .post(Uri.parse(action),
                body: wrongMeaningFields(
                    (word: r.word, sentence: r.sentence, shownTr: r.shownTr, senseId: r.senseId, confidence: r.confidence, dictVersion: r.dictVersion, engineVersion: r.engineVersion),
                    fields: fields))
            .timeout(const Duration(seconds: 20));
        if (res.statusCode >= 200 && res.statusCode < 400) {
          user.markSenseFeedbackReported(r.id);
          sent++;
        } else {
          break;
        }
      } catch (_) {
        break; // offline or the form is unreachable: try again later
      }
    }
  } finally {
    if (client == null) c.close();
    _sendingWrong = false;
  }
  return sent;
}
