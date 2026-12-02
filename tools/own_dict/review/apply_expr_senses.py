"""Applies the expression lists Hamit sent back ("Yeni Sözlük" sheet: Anlam ID,
İngilizce ifade, Kategori, Tür, Türkçe anlam, İngilizce örnek cümle, Türkçe
örnek cümle, Kullanım etiketi, Editör notu; sheets made from the own_expr drafts).

For every (phrase, category) in the sheet that has an AI draft row (own_expr,
reviewed = 0), Hamit's list replaces the drafts: the old senses are hidden
("rej": 1, kept so sense numbers stay the same) and his senses are added as
checked ("rv": 1). A meaning a user contributed ("src": "storilex") stays.
Rows not in the sheet are left alone. Running it again changes nothing.

  python3 tools/own_dict/review/apply_expr_senses.py <workbook.xlsx> assets/dict.db lib/data/review_verified.dart
"""
import json
import sqlite3
import sys

import openpyxl

from apply_new_senses import cell, usage
from apply_review import write_verified


def main(xlsx, db_path, dart_out):
    ws = openpyxl.load_workbook(xlsx, data_only=True)['Yeni Sözlük']
    it = ws.iter_rows(values_only=True)
    head = [cell(h) for h in next(it)]
    new = {}
    for r in it:
        d = {head[i]: cell(v) for i, v in enumerate(r) if i < len(head)}
        if not (d.get('İngilizce ifade') and d.get('Kategori') and d.get('Türkçe anlam')):
            continue
        note = usage(d.get('Kullanım etiketi'))
        new.setdefault((d['İngilizce ifade'], d['Kategori']), []).append(
            {'pos': d.get('Tür') or 'deyim', 'tr': d['Türkçe anlam'], 'note': note, 'en': '',
             'ex': d.get('İngilizce örnek cümle', ''), 'ex_tr': d.get('Türkçe örnek cümle', ''), 'rv': 1})
    db = sqlite3.connect(db_path)
    changed = hidden = added = 0
    for (p, cat), senses in new.items():
        r = db.execute('SELECT senses FROM own_expr WHERE phrase=? AND cat=? AND reviewed = 0', (p, cat)).fetchone()
        if not r:
            print('no draft row, left alone:', p, cat)
            continue
        old = json.loads(r[0])
        done = any(s.get('rv') == 1 and s.get('tr') == senses[0]['tr'] and s.get('ex') == senses[0]['ex'] for s in old)
        out = []
        for s in old:
            if s.get('src') == 'storilex' or s.get('rej') == 1 or done:
                out.append(s)
                continue
            s = {k: v for k, v in s.items() if k not in ('wk', 'rv')}
            s['rej'] = 1
            hidden += 1
            out.append(s)
        if not done:
            out += senses
            added += len(senses)
        if out == old:
            continue
        db.execute('UPDATE own_expr SET senses=? WHERE phrase=? AND cat=?', (json.dumps(out, ensure_ascii=False), p, cat))
        changed += 1
    db.commit()
    n = write_verified(db, dart_out)
    print('expressions changed', changed, 'old senses hidden', hidden, 'new senses', added, 'verified senses', n)
    db.execute('VACUUM')
    db.close()


if __name__ == '__main__':
    if len(sys.argv) != 4:
        print(__doc__)
        sys.exit(2)
    main(*sys.argv[1:])
