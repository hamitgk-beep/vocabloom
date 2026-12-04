#!/usr/bin/env python3
"""Applies the checked list of fixes to the roots and affixes (Hamit, 2026-12-04).

The list (tools/roots/review/kok_ek_birlesik_duzeltmeler.xlsx, sheet "duzeltmeler") is two AI reviews of
assets/roots/roots.json merged and checked by Claude, approved by Hamit. Row ids are the review export's:
R-<root>[-NN], A-<affix>[-NN] (NN = 1-based position in the root's word list, before any removal).

  roots.json   bicimler, anlam_tr/en (root/affix rows), bolunus, aile "çıkar" (word removed),
               parca_anlami (what one part means in one word -> "part_fixes", read by lib/nlp/word_roots.dart)
  dict.db      sozcuk_turu_anlami and ornek: the Turkish of a word as a part of speech and its example, in the
               word's own_word row. A wrong sense gets "rej": 1 (kept, so sense numbers stay); the fixed one is
               added at the end as checked ("rv": 1). lib/data/review_verified.dart is written again.

  python3 tools/roots/apply_root_review.py tools/roots/review/kok_ek_birlesik_duzeltmeler.xlsx \
      assets/roots/roots.json assets/dict.db lib/data/review_verified.dart [--report report.json]
Running it again changes nothing.
"""
import argparse
import json
import os
import re
import sqlite3
import sys

import openpyxl

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(HERE, '..', 'own_dict', 'review')]
from apply_review import write_verified  # noqa: E402
from gloss_en import MANUAL, en_of  # noqa: E402

SEG = re.compile(r' \+ (?=[a-zA-Z~]+ = )')
LINE = re.compile(r'^(isim|fiil|sıfat|zarf|edat|bağlaç|zamir):\s*(.+)$')


def cell(v):
    return ' '.join(str(v).split()) if v is not None else ''


def pos_lines(text):
    out = {}
    for part in (text or '').split(' | '):
        m = LINE.match(part.strip())
        if m:
            out[m.group(1)] = m.group(2).strip()
    return out


def example(text):
    """'fiil: English sentence. (Türkçesi.)' -> {pos: (en, tr)}"""
    out = {}
    for part in (text or '').split(' | '):
        m = LINE.match(part.strip())
        if not m:
            continue
        body = m.group(2).strip()
        k = body.rfind(' (')
        if k > 0 and body.endswith(')'):
            out[m.group(1)] = (body[:k].strip(), body[k + 2:-1].strip())
        else:
            out[m.group(1)] = (body, '')
    return out


def short(tr):
    return ', '.join(t.strip() for t in tr.split(',')[:2])


def load_rows(xlsx):
    ws = openpyxl.load_workbook(xlsx, data_only=True)['duzeltmeler']
    it = ws.iter_rows(values_only=True)
    head = [cell(h) for h in next(it)]
    return [{head[i]: cell(v) for i, v in enumerate(r) if i < len(head)} for r in it if r and r[0]]


def entry_of(j, rid):
    """'R-cert' / 'R-cert-03' / 'A-un-01' -> (entry, word index or None)."""
    kind, rest = rid.split('-', 1)
    m = re.match(r'^(.*)-(\d\d)$', rest)
    eid, idx = (m.group(1), int(m.group(2)) - 1) if m else (rest, None)
    pool = j['roots'] if kind == 'R' else j['affixes']
    e = next(x for x in pool if x['id'] == eid)
    return e, idx


def joined(w):
    return ''.join(s.split('~')[0] for s in w.split('|')[0].split('·'))


def apply_roots(j, rows, report, words):
    removals = []
    fixes = j.setdefault('part_fixes', {})
    for r in rows:
        if not r['id'].startswith(('R-', 'A-')):
            continue
        e, idx = entry_of(j, r['id'])
        a, new = r['alan'], r['onerilen']
        if idx is None:
            if a == 'bicimler':
                e['forms'] = [f.strip() for f in new.split('/') if f.strip()]
            elif a in ('anlam_tr', 'anlam_en'):
                e[a[-2:]] = new
            continue
        # By the word, not the position: positions move once a word is removed.
        idx = next((k for k, x in enumerate(e['words']) if joined(x) == words.get(r['id'])), None)
        if idx is None:
            continue  # removed on an earlier run
        w = e['words'][idx]
        if a == 'aile' and new == 'çıkar':
            removals.append((e, w))
        elif a == 'bolunus':
            e['words'][idx] = new
        elif a == 'parca_anlami':
            word = joined(e['words'][idx])
            old_s, new_s = SEG.split(r['mevcut']), SEG.split(new)
            for k, seg in enumerate(new_s):
                if k < len(old_s) and old_s[k] == seg:
                    continue
                text, gloss = seg.split(' = ', 1)
                if gloss.endswith('(kök)') or gloss.startswith('temel kelime'):
                    continue
                en = en_of(gloss, MANUAL)
                if en is None:
                    report['part_fix_without_en'].append([word, text, gloss])
                    en = gloss
                fixes.setdefault(word, {})[text] = [gloss, en]
    for e, w in removals:
        if w in e['words']:
            e['words'].remove(w)
            report['removed_words'].append([e['id'], w])
    j['part_fixes'] = {k: fixes[k] for k in sorted(fixes)}


def dump_roots(j, path):
    # The file's own layout: one part, root, affix or word fix per line.
    c = lambda v: json.dumps(v, ensure_ascii=False)  # noqa: E731
    out = ['{', ' "meta": {']
    out.append(',\n'.join(f'   {c(k)}: {c(v)}' for k, v in j['meta'].items()))
    out.append(' },')
    out.append(' "parts": {')
    out.append(',\n'.join(f'  {c(k)}: {c(v)}' for k, v in j['parts'].items()))
    out.append(' },')
    for key in ('roots', 'affixes'):
        out.append(f' "{key}": [')
        out.append(',\n'.join(f'  {c(e)}' for e in j[key]))
        out.append(' ],')
    out.append(' "part_fixes": {')
    out.append(',\n'.join(f'  {c(k)}: {c(v)}' for k, v in j['part_fixes'].items()))
    out.append(' }')
    out.append('}')
    with open(path, 'w', encoding='utf-8') as f:
        f.write('\n'.join(out) + '\n')


POS_WN = {'isim': 'n', 'fiil': 'v', 'sıfat': 'a', 'zarf': 'r'}


def drop_family_pos(db, word, pos, report):
    """A rare part of speech that comes from WordNet, not from the own row ("sensitive" as a noun):
    the word-family table stops listing the word as that part of speech."""
    p = POS_WN.get(pos)
    if not p:
        return False
    hit = False
    for gid, members in db.execute('SELECT g.id, g.members FROM famg g JOIN fam f ON f.gid = g.id WHERE f.word = ?', (word,)).fetchall():
        ms = json.loads(members)
        keep = [m for m in ms if not (m[0] == word and m[1] == p)]
        if len(keep) != len(ms) and any(m[0] == word for m in keep):
            db.execute('UPDATE famg SET members = ? WHERE id = ?', (json.dumps(keep, ensure_ascii=False), gid))
            report['family_pos_dropped'].append([word, pos])
            hit = True
    return hit


def own_row(db, word):
    r = db.execute('SELECT senses, reviewed FROM own_word WHERE word=?', (word,)).fetchone()
    if r is None:
        return None, True
    if r[1] != 0:
        return None, False  # a user's verified contribution: left as it is
    return json.loads(r[0]), False


def apply_dict(db, rows, words, report):
    by_word = {}
    for r in rows:
        if r['alan'] in ('sozcuk_turu_anlami', 'ornek') and r['id'] in words:
            by_word.setdefault(words[r['id']], []).append(r)
    for word, rs in by_word.items():
        senses, missing = own_row(db, word)
        if senses is None and not missing:
            report['skipped_user_rows'].append(word)
            continue
        senses = senses or []
        before = json.dumps(senses, ensure_ascii=False)
        exs = {}
        for r in rs:
            if r['alan'] == 'ornek':
                exs.update(example(r['onerilen']))
        for r in rs:
            if r['alan'] != 'sozcuk_turu_anlami':
                continue
            old = pos_lines(r['mevcut'])
            new = {} if r['onerilen'] == 'çıkar' else pos_lines(r['onerilen'])
            for p, t in old.items():
                if new.get(p) == t:
                    continue
                hit = False
                for s in senses:
                    if s.get('pos') == p and short(s.get('tr', '')) == t:
                        s['rej'] = 1  # already 1 on a second run
                        hit = True
                if not hit and p not in new and not drop_family_pos(db, word, p, report):
                    report['not_in_own_row'].append([word, p, t])
            for p, t in new.items():
                if old.get(p) == t:
                    continue
                if any(s.get('rej') != 1 and s.get('rv') == 1 and s.get('pos') == p and s.get('tr') == t for s in senses):
                    continue
                en, extr = exs.pop(p, ('', ''))
                senses.append({'pos': p, 'tr': t, 'note': '', 'en': '', 'ex': en, 'ex_tr': extr, 'rv': 1, 'src': 'roots_review'})
        # Examples for a part of speech whose meaning stays: on its first checked sense without one,
        # else on a new checked sense with the meaning the word already shows for it.
        shown = pos_lines(next((r['mevcut_satir'] for r in rs), ''))
        for p, (en, extr) in exs.items():
            if any(s.get('rej') != 1 and s.get('pos') == p and s.get('ex') == en for s in senses):
                continue
            target = next((s for s in senses if s.get('rej') != 1 and s.get('rv') == 1 and s.get('pos') == p and not s.get('ex')), None)
            if target is not None:
                target['ex'], target['ex_tr'] = en, extr
                continue
            tr = next((s['tr'] for s in senses if s.get('rej') != 1 and s.get('rv') == 1 and s.get('pos') == p), None) or shown.get(p)
            if not tr:
                report['example_without_meaning'].append([word, p, en])
                continue
            senses.append({'pos': p, 'tr': tr, 'note': '', 'en': '', 'ex': en, 'ex_tr': extr, 'rv': 1, 'src': 'roots_review'})
        after = json.dumps(senses, ensure_ascii=False)
        if after == before:
            continue
        if missing:
            db.execute("INSERT INTO own_word(word, senses, keep_tr, status, reviewed, source) "
                       "VALUES (?, ?, '[]', 'ai_draft_unreviewed', 0, 'roots_review')", (word, after))
            report['created_rows'].append(word)
        else:
            db.execute('UPDATE own_word SET senses=? WHERE word=?', (after, word))
            report['changed_rows'].append(word)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('xlsx')
    ap.add_argument('roots')
    ap.add_argument('db')
    ap.add_argument('dart')
    ap.add_argument('--report')
    a = ap.parse_args(argv)
    rows = load_rows(a.xlsx)
    with open(a.roots, encoding='utf-8') as f:
        j = json.load(f)
    # The word each row is about and the part-of-speech lines the review saw, before anything changes.
    words, seen = {}, {}
    ws = openpyxl.load_workbook(a.xlsx, data_only=True)
    if 'satirlar' in ws.sheetnames:
        it = ws['satirlar'].iter_rows(values_only=True)
        next(it)
        for rid, word, lines in it:
            words[cell(rid)], seen[cell(rid)] = cell(word), cell(lines)
    for r in rows:
        r['mevcut_satir'] = seen.get(r['id'], '')
    report = {k: [] for k in ('removed_words', 'part_fix_without_en', 'changed_rows', 'created_rows', 'skipped_user_rows',
                              'not_in_own_row', 'example_without_meaning', 'family_pos_dropped')}
    apply_roots(j, rows, report, words)
    m = j['meta']
    m['reviewed'] = False
    m['review'] = ('2026-12-04: checked by two AI reviewers, merged and checked by Claude, approved by Hamit '
                   '(tools/roots/review/kok_ek_birlesik_duzeltmeler.xlsx). Not yet checked word by word by a person.')
    dump_roots(j, a.roots)
    db = sqlite3.connect(a.db)
    apply_dict(db, rows, words, report)
    db.commit()
    n = write_verified(db, a.dart)
    db.close()
    summary = {k: len(v) for k, v in report.items()}
    summary['review_verified'] = n
    summary['part_fix_words'] = len(j['part_fixes'])
    print(json.dumps(summary, ensure_ascii=False, indent=1))
    if a.report:
        with open(a.report, 'w', encoding='utf-8') as f:
            json.dump(report, f, ensure_ascii=False, indent=1)
    return 0


if __name__ == '__main__':
    sys.exit(main())
