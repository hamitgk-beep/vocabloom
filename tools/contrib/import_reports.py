#!/usr/bin/env python3
"""Adds the meanings learners reported with "Sözlüğe ekle ve bildir" to
assets/dict.db as AI drafts (Hamit, 2026-12-07: "Ben kontrol etmek istemiyorum
... direk ekleyebilir sözlüğe").

  python3 -I tools/contrib/import_reports.py assets/dict.db REPORTS.csv [--report out.json]

REPORTS.csv is the published CSV of the Google Form "Storilex sözlük
bildirimleri" (columns Timestamp, Kelime, Türkçe, İngilizce tanım, Kaynak,
Sürüm; see lib/online/meaning_report.dart). The form is open to anyone who
has the app, so every row is checked before it is used:

  * the word: lower-case English letters, with spaces, hyphens or an
    apostrophe, at most 40 characters; the Turkish: letters and , ; ( ) ' -
    only, at most 80 characters, no vulgar term (meaning_cleanup.VULGAR);
  * test rows (Kaynak "test" or Sürüm "dev") are skipped;
  * "Anlam yanlış" reports (Kaynak "wrong_meaning:...", the book sentence in
    the definition column) are skipped: they are for review only;
  * the AI service (Kaynak "ai:<provider>:<model>") must be one whose terms
    leave the output to the customer and allow publishing it (PROVIDERS, the
    same list as registry.json storilex_user_report provider_terms); answers
    of other services (OpenRouter, Ollama, a custom address, Azure) stay only
    in the learner's own dictionary;
  * a word the dictionary already has Turkish for (syn.tr of one of its
    senses, ft, or an own_word row) is skipped: a report never replaces or
    adds to an existing meaning;
  * when a word was reported more than once, the Turkish reported most often
    wins (the earliest on a tie).

Each new word gets one own_word row: status ai_draft_unreviewed, reviewed 0,
source user_report, one sense {tr, en (the dictionary's English definition
the app sent, if any), src "user_report", via "<Kaynak>"}. The app shows it
as an AI draft. Running it again with the same CSV changes nothing.
"""
import argparse
import csv
import io
import json
import os
import re
import sqlite3
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(REPO, 'tools', 'own_dict', 'fixes'))
from meaning_cleanup import _vulgar  # noqa: E402

# Read 2026-12-07; see registry.json storilex_user_report.
PROVIDERS = {'anthropic', 'openai', 'gemini', 'groq', 'mistral', 'deepseek', 'xai'}

WORD = re.compile(r"^[a-z](?:[a-z' -]{0,38}[a-z])?$")
TURKISH = re.compile(r"^[A-Za-zÇĞİÖŞÜÂÎÛçğıöşüâîû ,;()'’-]{1,80}$")


def clean(s):
    return re.sub(r'\s+', ' ', (s or '').replace('\t', ' ')).strip()


def read_reports(text):
    """Rows of the form's CSV as dicts with keys word, tr, en, source, version, time."""
    out = []
    for r in csv.DictReader(io.StringIO(text)):
        get = lambda *names: next((r[n] for n in names if n in r and r[n] is not None), '')  # noqa: E731
        out.append({'time': clean(get('Timestamp', 'Zaman damgası')), 'word': clean(get('Kelime')).lower(),
                    'tr': clean(get('Türkçe')), 'en': clean(get('İngilizce tanım')),
                    'source': clean(get('Kaynak')), 'version': clean(get('Sürüm'))})
    return out


def usable(r):
    """Why a report is not used, or None when it is usable."""
    if r['source'].lower() == 'test' or r['version'].lower() == 'dev':
        return 'test'
    # "Anlam yanlış" reports share the form (the sentence is in the definition
    # column); they are for review, never a meaning to add.
    if r['source'].startswith('wrong_meaning'):
        return 'wrong_meaning'
    parts = r['source'].split(':')
    if parts[0] != 'ai' or len(parts) < 2 or parts[1] not in PROVIDERS:
        return 'provider_not_listed'
    if not WORD.match(r['word']):
        return 'bad_word'
    if not TURKISH.match(r['tr']) or not re.search(r'[^\W\d_]', r['tr']):
        return 'bad_turkish'
    if _vulgar(r['tr']) or _vulgar(r['word']):
        return 'vulgar'
    return None


def has_turkish(db):
    have = {w for (w,) in db.execute(
        "SELECT s.lemma FROM sense s JOIN syn y ON y.id = s.syn_id WHERE y.tr IS NOT NULL AND y.tr NOT IN ('', '[]')")}
    have |= {w for (w,) in db.execute('SELECT word FROM ft')}
    have |= {w for (w,) in db.execute('SELECT word FROM own_word')}
    return have


def choose(reports):
    """word -> the report whose Turkish was reported most often (earliest on a tie)."""
    by = defaultdict(list)
    for r in reports:
        by[r['word']].append(r)
    out = {}
    for w, rs in by.items():
        n = Counter(r['tr'].lower() for r in rs)
        best = max(rs, key=lambda r: (n[r['tr'].lower()], -rs.index(r)))
        out[w] = best
    return out


def apply(db, reports):
    st = Counter(rows=len(reports))
    ok = []
    for r in reports:
        why = usable(r)
        if why:
            st['skipped_' + why] += 1
        else:
            ok.append(r)
    have = has_turkish(db)
    added = []
    for w, r in sorted(choose(ok).items()):
        if w in have:
            st['skipped_has_turkish'] += 1
            continue
        sense = {'pos': '', 'tr': r['tr'], 'note': '', 'en': r['en'], 'src': 'user_report', 'via': r['source'] or 'ai'}
        db.execute("INSERT INTO own_word(word, senses, keep_tr, status, reviewed, action, source, note) "
                   "VALUES (?, ?, '[]', 'ai_draft_unreviewed', 0, NULL, 'user_report', ?)",
                   (w, json.dumps([sense], ensure_ascii=False), f'reported {r["time"]}'.strip()))
        added.append(w)
    st['words_added'] = len(added)
    return dict(st), added


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('dict')
    ap.add_argument('csv')
    ap.add_argument('--report')
    a = ap.parse_args(argv)
    with open(a.csv, encoding='utf-8-sig') as f:
        reports = read_reports(f.read())
    db = sqlite3.connect(a.dict)
    st, added = apply(db, reports)
    db.commit()
    if added:
        db.execute('VACUUM')
    db.close()
    st['added'] = added
    print(json.dumps(st, ensure_ascii=False, indent=1))
    if a.report:
        with open(a.report, 'w', encoding='utf-8') as f:
            json.dump(st, f, ensure_ascii=False, indent=1)
    return 0


if __name__ == '__main__':
    sys.exit(main())
