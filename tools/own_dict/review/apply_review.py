"""Applies Hamit's review workbook (tools/own_dict/review/make_review_sheet.py,
filled in by Hamit) to the own dictionary's AI draft rows (own_word).

  Doğru    the sense is checked by a person: "rv": 1
  Düzelt   its Turkish becomes "Doğru Türkçe", then as Doğru
  Yanlış   "rej": 1: never shown or used again (kept in the row, so the
           numbers of the other senses stay the same)
  Ekle     (sheet "Eksik") a new sense at the end of the row, "rv": 1
Hamit's example translation ("Örnek cümle Türkçesi") and a proposed new
example replace the draft's. A row whose draft Turkish is no longer the one
in the workbook is skipped and listed. The editor notes are printed for a
person; only the part-of-speech fixes they ask for (POS_FIX) are applied.

"rv" alone is not proof: lib/data/review_verified.dart lists every reviewed
sense with its Turkish (written here), and the app counts a sense as checked
only when both agree (DictDb.tiered).

  python3 tools/own_dict/review/apply_review.py <workbook.xlsx> assets/dict.db lib/data/review_verified.dart
Running it again changes nothing.
"""
import json
import sqlite3
import sys

import openpyxl

# Part-of-speech fixes Hamit asked for in his editor notes (parti 1).
POS_FIX = {('hard', 3): 'zarf', ('without', 4): 'edat', ('around', 3): 'edat'}
POS = {'noun': 'isim', 'verb': 'fiil', 'adj': 'sıfat', 'adv': 'zarf', 'prep': 'edat', 'conj': 'bağlaç',
       'pron': 'zamir', 'det': 'belirleyici', 'intj': 'ünlem', 'num': 'sayı', 'particle': 'edat'}


def cell(v):
    return ' '.join(str(v).split()) if v is not None else ''


def rows(ws):
    it = ws.iter_rows(values_only=True)
    head = [cell(h) for h in next(it)]
    for r in it:
        d = {head[i]: cell(v) for i, v in enumerate(r) if i < len(head)}
        if d.get('Kelime'):
            yield d


def main(xlsx, db_path, dart_out):
    wb = openpyxl.load_workbook(xlsx, data_only=True)
    db = sqlite3.connect(db_path)
    senses = {}

    def row(w):
        if w not in senses:
            r = db.execute('SELECT senses, reviewed FROM own_word WHERE word=?', (w,)).fetchone()
            senses[w] = json.loads(r[0]) if r and r[1] == 0 else None
        return senses[w]

    stats = {'Doğru': 0, 'Düzelt': 0, 'Yanlış': 0, 'Ekle': 0, 'skipped': 0, 'blank': 0}
    notes = []
    for sheet in ('Şüpheli', 'Belirsiz'):
        if sheet not in wb.sheetnames:
            continue
        for d in rows(wb[sheet]):
            w, k = d['Kelime'], d.get('Karar', '')
            if d.get('Editör notu'):
                notes.append(f"{w} #{d['Sıra']}: {d['Editör notu']}")
            if k not in ('Doğru', 'Düzelt', 'Yanlış'):
                stats['blank'] += 1
                continue
            ss = row(w)
            i = int(float(d['Sıra'])) - 1
            if ss is None or i >= len(ss):
                stats['skipped'] += 1
                print('skipped (no draft row)', w, d['Sıra'])
                continue
            s = ss[i]
            want = cell(s.get('tr'))
            if want not in (d['Taslak Türkçe'], d.get('Doğru Türkçe')):
                stats['skipped'] += 1
                print('skipped (changed)', w, d['Sıra'], want, '|', d['Taslak Türkçe'])
                continue
            stats[k] += 1
            if k == 'Yanlış':
                s['rej'] = 1
                s.pop('wk', None)
                s.pop('rv', None)
                continue
            if k == 'Düzelt' and d.get('Doğru Türkçe'):
                s['tr'] = d['Doğru Türkçe']
            has_ex = bool(cell(s.get('ex')))
            if d.get('Önerilen yeni İngilizce örnek'):
                s['ex' if has_ex else 'en'] = d['Önerilen yeni İngilizce örnek']
                s['ex_tr'] = d.get('Önerilen örnek Türkçesi', '')
            elif d.get('Örnek cümle Türkçesi (kaynak)'):
                s['ex_tr'] = d['Örnek cümle Türkçesi (kaynak)']
            if (w, i + 1) in POS_FIX:
                s['pos'] = POS_FIX[(w, i + 1)]
            s['rv'] = 1
            s.pop('rej', None)
    if 'Eksik' in wb.sheetnames:
        for d in rows(wb['Eksik']):
            w = d['Kelime']
            if d.get('Editör notu'):
                notes.append(f"{w} (eksik): {d['Editör notu']}")
            if d.get('Karar') != 'Ekle':
                continue
            ss = row(w)
            tr = d.get('Türkçe (isterseniz düzeltin)') or d.get('Wiktionary Türkçesi')
            if ss is None or not tr:
                stats['skipped'] += 1
                continue
            if any(cell(s.get('tr')) == tr for s in ss):
                continue  # already added (running again)
            gloss = d['Wiktionary anlamı'].split('; ')[-1]
            ss.append({'pos': POS.get(d['Tür (İngilizce)'], d['Tür (İngilizce)']), 'tr': tr, 'note': '', 'en': gloss,
                       'ex': d.get('Yeni İngilizce örnek', ''), 'ex_tr': d.get('Örnek cümle Türkçesi', ''), 'rv': 1})
            stats['Ekle'] += 1
    changed = 0
    for w, ss in senses.items():
        if ss is None:
            continue
        old = db.execute('SELECT senses FROM own_word WHERE word=?', (w,)).fetchone()[0]
        new = json.dumps(ss, ensure_ascii=False)
        if json.loads(old) != ss:
            db.execute('UPDATE own_word SET senses=? WHERE word=?', (new, w))
            changed += 1
    db.commit()
    # Every reviewed sense in the database, with its Turkish (all workbooks so far).
    ver = []
    for w, js in db.execute('SELECT word, senses FROM own_word WHERE reviewed = 0 ORDER BY word'):
        for i, s in enumerate(json.loads(js)):
            if s.get('rv') == 1:
                ver.append((f'w:{w}#{i}', s['tr']))
    with open(dart_out, 'w', encoding='utf-8') as f:
        f.write('// GENERATED by tools/own_dict/review/apply_review.py from Hamit\'s review workbooks\n'
                '// (tools/own_dict/review/hamit_inceleme_*.xlsx) and assets/dict.db. Do not edit by hand.\n//\n'
                '// Senses of AI draft rows (own_word, reviewed = 0) that Hamit checked ("rv": 1):\n'
                '// key -> the Turkish he approved. DictDb.tiered counts a sense as checked only when it matches.\n\n'
                'const Map<String, String> reviewVerified = {\n')
        for k, t in ver:
            f.write(f"  {json.dumps(k, ensure_ascii=False)}: {json.dumps(t, ensure_ascii=False)},\n".replace('$', '\\$'))
        f.write('};\n')
    db.execute('VACUUM')
    db.close()
    print(stats, 'rows changed', changed, 'verified senses', len(ver))
    print('editor notes:', len(notes))
    for n in notes:
        print('  ', n)


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2], sys.argv[3])
