"""Applies Hamit's decisions on the capitalised AI draft senses (proper names,
languages, nationalities, letters: make_review_sheet.name()) that the word
lists left out ("Özel ad" sheet: Kelime, Sıra, Taslak Türkçe, Karar, Doğru Türkçe),
or on the unchecked senses left next to checked ones ("Anlam kararı" sheet, same columns;
a kept sense matching Wiktionary keeps its "wk" label there).

  Tut     the sense counts as checked ("rv": 1)
  Düzelt  the same, with Hamit's Turkish ("Doğru Türkçe")
  Kaldır  hidden ("rej": 1), kept so sense numbers stay the same
A row whose draft Turkish is no longer the one in the sheet is skipped and
listed. Running it again changes nothing.

A hidden sense that matched Wiktionary ("wk", sheet column "Wiktionary" =
"evet") was one of the word's leading meanings ("but": "ama, fakat"). Its
"Kaldır" means a checked sense already says the same ("ama, fakat"), so that
sense takes its place: the one sharing its first Turkish term, then the most
terms, gets
"wk": 1 (the shared terms are the Wiktionary match) and "ord": the hidden
sense's number, which DictDb.tiered sorts by. Without such a sense nothing moves.

  python3 tools/own_dict/review/apply_name_decisions.py <workbook.xlsx> assets/dict.db lib/data/review_verified.dart
"""
import json
import re
import sqlite3
import sys

import openpyxl

from apply_review import write_verified


def cell(v):
    return ' '.join(str(v).split()) if v is not None else ''


def main(xlsx, db_path, dart_out):
    wb = openpyxl.load_workbook(xlsx, data_only=True)
    # "Özel ad": capitalised drafts; "Anlam kararı": the unchecked senses left next to checked ones.
    names = 'Özel ad' in wb.sheetnames
    ws = wb['Özel ad'] if names else wb['Anlam kararı']
    it = ws.iter_rows(values_only=True)
    head = [cell(h) for h in next(it)]
    db = sqlite3.connect(db_path)
    counts = {'Tut': 0, 'Düzelt': 0, 'Kaldır': 0, 'skipped': 0}
    rows = {}
    heirs = []  # hidden leading senses: (word, index, Turkish)
    for r in it:
        d = {head[i]: cell(v) for i, v in enumerate(r) if i < len(head)}
        karar = d.get('Karar')
        if not d.get('Kelime') or karar not in ('Tut', 'Düzelt', 'Kaldır'):
            continue
        w, i = d['Kelime'], int(float(d['Sıra'])) - 1
        if w not in rows:
            got = db.execute('SELECT senses FROM own_word WHERE word=? AND reviewed = 0', (w,)).fetchone()
            rows[w] = json.loads(got[0]) if got else None
        senses = rows[w]
        tr = d.get('Doğru Türkçe') if karar == 'Düzelt' else d['Taslak Türkçe']
        if senses is None or not 0 <= i < len(senses):
            print('skipped (no such sense):', w, i + 1)
            counts['skipped'] += 1
            continue
        s = senses[i]
        if s.get('src'):
            # a meaning a user contributed: verified already, never hidden by a review
            counts['skipped'] += 1
            continue
        if cell(s.get('tr')) not in (d['Taslak Türkçe'], tr):
            print('skipped (draft changed):', w, i + 1, s.get('tr'))
            counts['skipped'] += 1
            continue
        if karar == 'Kaldır' and not names and s.get('wk') == 1 and d.get('Wiktionary') == 'evet':
            heirs.append((w, i, d['Taslak Türkçe']))
        if names or karar != 'Tut':
            # a kept sense that matches Wiktionary stays labelled (and keeps leading)
            s.pop('wk', None)
        if karar == 'Kaldır':
            s.pop('rv', None)
            s['rej'] = 1
        else:
            s.pop('rej', None)
            s['tr'] = tr
            s['rv'] = 1
        counts[karar] += 1
    def terms(t):
        return {x.strip().lower() for x in re.split(r'[,;()]', t or '') if x.strip()}

    counts['label moved'] = 0
    taken = set()
    for w, i, tr in heirs:
        senses, gone = rows[w], terms(tr)
        first = next(iter(sorted(terms(tr.split(',')[0]))), None)
        best = None
        for j, x in enumerate(senses):
            if j == i or (w, j) in taken or x.get('rej') == 1 or x.get('src') or x.get('rv') != 1:
                continue
            if 'ord' in x and x['ord'] < i:
                continue  # already holds an earlier place
            shared = terms(x.get('tr')) & gone
            # its first Turkish term counts most ("still": "hâlâ, henüz" over "yine de")
            score = (first in shared, len(shared))
            if shared and (best is None or score > best[0]):
                best = (score, j)
        if best:
            x = senses[best[1]]
            x['wk'] = 1
            x['ord'] = min(i, x.get('ord', i))
            taken.add((w, best[1]))
            counts['label moved'] += 1
    changed = 0
    for w, senses in rows.items():
        if senses is None:
            continue
        old = db.execute('SELECT senses FROM own_word WHERE word=?', (w,)).fetchone()[0]
        new = json.dumps(senses, ensure_ascii=False)
        if new != old:
            db.execute('UPDATE own_word SET senses=? WHERE word=?', (new, w))
            changed += 1
    db.commit()
    n = write_verified(db, dart_out)
    print('words changed', changed, counts, 'verified senses', n)
    db.execute('VACUUM')
    db.close()


if __name__ == '__main__':
    if len(sys.argv) != 4:
        print(__doc__)
        sys.exit(2)
    main(*sys.argv[1:])
