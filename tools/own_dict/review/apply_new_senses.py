"""Replaces the AI draft senses of a batch of words with the sense list Hamit
sent back instead of decisions ("Yeni Sözlük" sheet: Anlam ID, İngilizce,
Tür, Türkçe anlam, İngilizce örnek, Türkçe örnek). Hamit chose on 2026-11-30
that it replaces the old senses and counts as his check ("Yerine koy, onaylı say").

For every word in the sheet that has an AI draft row (own_word, reviewed = 0):
  - each old sense gets "rej": 1 (hidden, kept so sense numbers stay the same),
    except meanings users contributed (src "storilex"), which stay, without
    the Wiktionary mark, so they come after Hamit's list;
  - the new senses are appended with "rv": 1 and their example.
A capitalised headword with no row of its own ("God" next to "god", "ID")
gets a new row with just these senses; any other word with no draft row is
listed and left alone (a phrase such as "graveyard shift").
Running it again changes nothing. Then run apply_review.py's writer
(lib/data/review_verified.dart) via:

  python3 tools/own_dict/review/apply_new_senses.py <workbook.xlsx> assets/dict.db lib/data/review_verified.dart
"""
import json
import re
import sqlite3
import sys

import openpyxl

from apply_review import write_verified

BASE = ['isim', 'fiil', 'sıfat', 'zarf', 'edat', 'ünlem', 'bağlaç', 'zamir', 'belirleyici']
# Labels that do not start with a part of speech the app knows.
SPECIAL = {
    'özel ad': ('özel isim', ''),
    'fiil çekimi': ('fiil', 'çekimli biçim'),
    'fiil (çekimli)': ('fiil', 'çekimli biçim'),
    'isim çekimi': ('isim', 'çekimli biçim'),
    'kip yardımcı fiili': ('fiil', 'kip yardımcı fiili'),
    'ilgi zamiri': ('zamir', 'ilgi zamiri'),
    'soru zamiri': ('zamir', 'soru zamiri'),
    'soru belirleyicisi': ('belirleyici', 'soru'),
    'sıra sayısı': ('sıfat', 'sıra sayısı'),
    'sayı': ('sıfat', 'sayı'),
    'sıfat işlevi': ('sıfat', ''),
    'kalıp': ('fiil', 'kalıp'),
    'unvan (Miss)': ('isim', 'unvan'),
    'isim/fiilimsi': ('isim', 'fiilimsi'),
    'dönüşlü zamir': ('zamir', 'dönüşlü'),
    'vurgulayıcı zamir': ('zamir', 'vurgulayıcı'),
    'modal yardımcı fiil': ('yardımcı fiil', 'modal'),
    'fiil biçimi': ('fiil', 'çekimli biçim'),
    'sayı sıfatı': ('sıfat', 'sayı'),
    'isim, sıfat': ('isim', ''),
    'isim, sayı': ('isim', 'sayı'),
    'unvan': ('isim', 'unvan'),
    'kısaltma': ('isim', 'kısaltma'),
    'iyelik': ('zamir', 'iyelik'),
    'iyelik zamiri': ('zamir', 'iyelik'),
    'sıfat/zarf (Britanya, argo)': ('sıfat', 'Britanya, argo'),
}
# Labels whose head is several words: "edat öbeği (according to)" -> edat, note "according to".
HEADS = {'edat öbeği': ('edat', ''), 'edat işlevli': ('edat', ''), 'yardımcı fiil': ('yardımcı fiil', ''),
         'özel ad': ('özel isim', ''), 'özel isim': ('özel isim', ''), 'hitap': ('isim', 'hitap'), 'kısaltma': ('isim', 'kısaltma'), 'simge': ('isim', 'simge'), 'sayı': ('sıfat', 'sayı')}


def pos_note(label):
    """"isim (elektronik)" -> ("isim", "elektronik")."""
    label = ' '.join(str(label or '').split())
    if label in SPECIAL:
        return SPECIAL[label]
    m = re.match(r'^(.+?)\s*\((.*)\)$', label)
    if m and m.group(1) in HEADS:
        pos, note = HEADS[m.group(1)]
        return pos, ', '.join(x for x in (note, m.group(2).strip()) if x)
    m = re.match(r'^(\S+)\s*(?:\((.*)\))?$', label)
    if m and (m.group(1) in BASE or m.group(1) == 'kalıp'):
        return m.group(1), (m.group(2) or '').strip()
    return label, ''


# The 5.000-10.000 lists name the columns in English terms and the part of
# speech in English ("noun"), with a separate usage label ("Tıp, eskimiş").
COLUMNS = {'İngilizce kelime': 'İngilizce', 'Kelime türü': 'Tür',
           'İngilizce örnek cümle': 'İngilizce örnek', 'Türkçe örnek cümle': 'Türkçe örnek'}
EN_POS = {'noun': ('isim', ''), 'verb': ('fiil', ''), 'adjective': ('sıfat', ''), 'adverb': ('zarf', ''),
          'proper noun': ('özel isim', ''), 'abbreviation': ('isim', 'kısaltma'), 'interjection': ('ünlem', ''),
          'preposition': ('edat', ''), 'numeral': ('sıfat', 'sayı'), 'pronoun': ('zamir', ''),
          'conjunction': ('bağlaç', ''), 'determiner': ('belirleyici', ''), 'prefix': ('önek', ''),
          'suffix': ('sonek', ''), 'modal verb': ('yardımcı fiil', 'modal')}
# Usage labels in the words the app already shows ("US" -> "ABD").
LABEL_WORDS = {'US': 'ABD', 'UK': 'Britanya'}


def usage(label):
    """"Tıp, eskimiş" -> "tıp, eskimiş"; "UK, Günlük konuşma" -> "Britanya, günlük konuşma"."""
    out = []
    for p in str(label or '').split(','):
        words = [LABEL_WORDS.get(w, w) for w in p.split()]
        if words and not words[0][:2].isupper() and words[0] not in LABEL_WORDS.values():
            words[0] = words[0][0].lower() + words[0][1:]
        if words:
            out.append(' '.join(words))
    return ', '.join(out)


def cell(v):
    return ' '.join(str(v).split()) if v is not None else ''


def main(xlsx, db_path, dart_out):
    ws = openpyxl.load_workbook(xlsx, data_only=True)['Yeni Sözlük']
    it = ws.iter_rows(values_only=True)
    head = [COLUMNS.get(cell(h), cell(h)) for h in next(it)]
    new = {}
    for r in it:
        d = {head[i]: cell(v) for i, v in enumerate(r) if i < len(head)}
        if d.get('İngilizce') and d.get('Türkçe anlam'):
            pos, note = EN_POS.get(d.get('Tür')) or pos_note(d.get('Tür'))
            note = ', '.join(x for x in (note, usage(d.get('Kullanım etiketi'))) if x)
            new.setdefault(d['İngilizce'], []).append(
                {'pos': pos, 'tr': d['Türkçe anlam'], 'note': note, 'en': '',
                 'ex': d.get('İngilizce örnek', ''), 'ex_tr': d.get('Türkçe örnek', ''), 'rv': 1})
    db = sqlite3.connect(db_path)
    # A capitalised headword ("Chinese") is the row of its lower-case
    # spelling, unless the sheet has that one too ("God" next to "god": a name,
    # left alone). Spellings that land on one row ("Co", "CO") share it, in sheet order.
    target = {}
    for w, senses in new.items():
        if w != w.lower() and w.lower() not in new and not db.execute('SELECT 1 FROM own_word WHERE word=?', (w,)).fetchone():
            w = w.lower()
        target.setdefault(w, []).extend(senses)
    changed = hidden = added = created = 0
    for w, senses in target.items():
        r = db.execute('SELECT senses FROM own_word WHERE word=? AND reviewed = 0', (w,)).fetchone()
        if not r and w != w.lower() and re.fullmatch(r"[A-Za-z][A-Za-z'-]*", w) \
                and not db.execute('SELECT 1 FROM own_word WHERE word=?', (w,)).fetchone():
            # A capitalised headword of its own ("God", "China", "ID"): a new row
            # with only Hamit's senses; the lower-case row ("god") stays as it is.
            db.execute("INSERT INTO own_word(word, senses, keep_tr, status, reviewed, source) "
                       "VALUES (?, ?, '[]', 'ai_draft_unreviewed', 0, 'hamit_review')",
                       (w, json.dumps(senses, ensure_ascii=False)))
            created += 1
            added += len(senses)
            continue
        if not r:
            print('no draft row, left alone:', w)
            continue
        old = json.loads(r[0])
        done = any(s.get('rv') == 1 and s.get('tr') == senses[0]['tr'] and s.get('ex') == senses[0]['ex'] for s in old)
        out = []
        for s in old:
            if s.get('src') == 'storilex' or s.get('rej') == 1 or done:
                # A user's meaning stays, but after Hamit's list: it no longer
                # leads as a Wiktionary match ("order": "sipariş vermek").
                out.append({k: v for k, v in s.items() if k != 'wk'} if s.get('src') == 'storilex' else s)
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
        db.execute('UPDATE own_word SET senses=? WHERE word=?', (json.dumps(out, ensure_ascii=False), w))
        changed += 1
    db.commit()
    n = write_verified(db, dart_out)
    print('words changed', changed, 'capitalised rows created', created, 'old senses hidden', hidden, 'new senses', added, 'verified senses', n)
    db.execute('VACUUM')
    db.close()


if __name__ == '__main__':
    if len(sys.argv) != 4:
        print(__doc__)
        sys.exit(2)
    main(*sys.argv[1:])
