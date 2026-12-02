"""Adds the Turkish and example sentences Hamit filled in for word-family
members ("Aile" sheet: Kök, Kelime, Kelime türü, Türkçe anlam, İngilizce örnek
cümle, Türkçe örnek cümle; see the 5th item of the dictionary review).

Each filled row becomes a checked sense ("rv": 1) of the word's own_word row:
appended to an existing row (its other senses stay as they are), or a new row
when the word has none. "YOK" (not a real word) and empty rows are skipped.
Running it again changes nothing.

  python3 tools/own_dict/review/apply_family.py <workbook.xlsx> assets/dict.db lib/data/review_verified.dart
"""
import json
import sqlite3
import sys

import openpyxl

from apply_review import write_verified

POS = {'noun': 'isim', 'verb': 'fiil', 'adjective': 'sıfat', 'adverb': 'zarf'}


def cell(v):
    return ' '.join(str(v).split()) if v is not None else ''


def main(xlsx, db_path, dart_out):
    ws = openpyxl.load_workbook(xlsx, data_only=True)['Aile']
    it = ws.iter_rows(values_only=True)
    head = [cell(h) for h in next(it)]
    db = sqlite3.connect(db_path)
    added = created = skipped = 0
    for r in it:
        d = {head[i]: cell(v) for i, v in enumerate(r) if i < len(head)}
        w, tr = d.get('Kelime'), d.get('Türkçe anlam')
        if not w or not tr or tr.upper() == 'YOK':
            skipped += 1
            continue
        sense = {'pos': POS.get(d.get('Kelime türü'), d.get('Kelime türü')), 'tr': tr, 'note': '', 'en': '',
                 'ex': d.get('İngilizce örnek cümle', ''), 'ex_tr': d.get('Türkçe örnek cümle', ''), 'rv': 1}
        row = db.execute('SELECT senses, reviewed FROM own_word WHERE word=?', (w,)).fetchone()
        if row is None:
            db.execute("INSERT INTO own_word(word, senses, keep_tr, status, reviewed, source) "
                       "VALUES (?, ?, '[]', 'ai_draft_unreviewed', 0, 'hamit_family')",
                       (w, json.dumps([sense], ensure_ascii=False)))
            created += 1
            added += 1
            continue
        if row[1] != 0:
            # a user's verified contribution: left as it is
            skipped += 1
            continue
        senses = json.loads(row[0])
        if any(s.get('rv') == 1 and s.get('tr') == tr and s.get('pos') == sense['pos'] for s in senses):
            continue
        senses.append(sense)
        db.execute('UPDATE own_word SET senses=? WHERE word=?', (json.dumps(senses, ensure_ascii=False), w))
        added += 1
    db.commit()
    n = write_verified(db, dart_out)
    print('senses added', added, 'new rows', created, 'skipped', skipped, 'verified senses', n)
    db.execute('VACUUM')
    db.close()


if __name__ == '__main__':
    if len(sys.argv) != 4:
        print(__doc__)
        sys.exit(2)
    main(*sys.argv[1:])
