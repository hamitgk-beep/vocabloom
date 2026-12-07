#!/usr/bin/env python3
"""Puts the hand translations of tools/data/hand_translations.tsv.gz into
assets/dict.db (Hamit, 2026-12-04, project thread "Kaynaksız sözlük
kayıtlarını çeviri için hazırla").

  python3 -I tools/lexicon_provenance/apply_hand_tr.py assets/dict.db --raw RAW [--report out.json]

The file holds Turkish meanings that Hamit wrote, with the help of an AI
assistant, for WordNet senses (id S<syn id>) and expressions (id E<expr id>)
whose Turkish had no known source. Rows with dosya E01-E10 (2026-12-07,
"Türkçesi olmayan kelimeler") are WordNet senses that had no Turkish at all;
they were translated the same way. RAW is the directory of the raw build
inputs (kenet.xml, ili-map-pwn30.tab, wordnet/, eng-tur.tei), the same as
inventory.py --raw; it tells which of the old Turkish terms are KeNet's.

  * syn.tr: the old terms that KeNet (CC BY-SA 4.0) gives for that synset,
    in their old order, then the hand terms (a term in both is placed with the
    hand terms). Old terms that are not KeNet's
    (AI drafts of pretranslate.py) are replaced by the hand terms.
  * expr.tr: the hand value replaces the old one, unless the old value is one
    a build step with a known source produced (KeNet, FreeDict, Wiktionary) or
    one of Storilex's own sheets gives (contributor phrases and edits,
    expr_fixes.py, categories.py); those are kept.
  * A row with an empty hand value is left as it is.

Each row's English must still be the one that was translated (the export
showed the synset's words and the expression's phrase); otherwise the script
stops without writing. Running it again changes nothing.
"""
import argparse
import gzip
import json
import os
import re
import sqlite3
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
DATA = os.path.join(REPO, 'tools', 'data', 'hand_translations.tsv.gz')
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(REPO, 'tools', 'own_dict', 'fixes'))
from meaning_cleanup import KEEP_EN, _vulgar  # noqa: E402


# Standard Turkish names that contain a word of the vulgar list: kept.
# ("bok böceği" is the dung beetle, WordNet "tumblebug".)
NOT_VULGAR = {'bok böceği'}


def vulgar(term):
    return term.lower() not in NOT_VULGAR and _vulgar(term)


def clean(s):
    return re.sub(r'\s+', ' ', (s or '').replace('\t', ' ')).strip()


def terms(value):
    """A hand value ("kişi, insan") as syn.tr terms."""
    out = []
    for t in re.split(r'[,;]', value or ''):
        t = t.strip()
        if t and t.lower() not in {x.lower() for x in out}:
            out.append(t)
    return out


def read_hand(path=DATA):
    rows = {}
    with gzip.open(path, 'rt', encoding='utf-8') as f:
        head = f.readline().rstrip('\n').split('\t')
        for line in f:
            r = dict(zip(head, line.rstrip('\n').split('\t')))
            rows[r['id']] = r
    return rows


def syn_english(words_json):
    return clean(', '.join(w.replace('_', ' ') for w in json.loads(words_json or '[]')[:6]))


def apply(db, hand, kenet_words, keep_expr):
    """kenet_words: syn id -> set of lowered KeNet words. keep_expr: expr ids
    whose current tr comes from a known build source."""
    st = Counter()
    syn_up, expr_up = [], []
    for hid, h in hand.items():
        if not h['tr']:
            st['empty_skipped'] += 1
            continue
        num = int(hid[1:])
        if hid[0] == 'S':
            row = db.execute('SELECT words, tr FROM syn WHERE id = ?', (num,)).fetchone()
            if row is None or syn_english(row[0]) != h['en']:
                raise SystemExit(f'{hid}: English is not the translated one ({row and syn_english(row[0])!r} != {h["en"]!r})')
            old = json.loads(row[1]) if row[1] else []
            new = terms(h['tr'])
            if any(vulgar(t) for t in new):
                ls = [r[0] for r in db.execute('SELECT lemma FROM sense WHERE syn_id = ?', (num,))]
                if not all(x in KEEP_EN for x in ls):
                    st['syn_vulgar_terms_left_out'] += sum(1 for t in new if vulgar(t))
                    new = [t for t in new if not vulgar(t)]
            low = {t.lower() for t in new}
            kw = kenet_words.get(num, set())
            kept = [t for t in old if t.lower() in kw and t.lower() not in low]
            dropped = [t for t in old if t.lower() not in kw and t.lower() not in low]
            st['syn_kenet_terms_kept'] += len(kept)
            st['syn_ai_terms_dropped'] += len(dropped)
            # KeNet's terms stay in front, in their old order: the sense picker
            # and the word panel read the first terms.
            value = kept + new
            if value != old:
                syn_up.append((json.dumps(value, ensure_ascii=False), num))
        else:
            row = db.execute('SELECT phrase, tr FROM expr WHERE id = ?', (num,)).fetchone()
            if row is None or clean(row[0]) != h['en']:
                raise SystemExit(f'{hid}: phrase is not the translated one ({row and row[0]!r} != {h["en"]!r})')
            if num in keep_expr:
                st['expr_known_source_kept'] += 1
                continue
            if row[1] != h['tr']:
                expr_up.append((h['tr'], num))
    db.executemany('UPDATE syn SET tr = ? WHERE id = ?', syn_up)
    db.executemany('UPDATE expr SET tr = ? WHERE id = ?', expr_up)
    st['syn_rows_changed'] = len(syn_up)
    st['expr_rows_changed'] = len(expr_up)
    return dict(st)


def raw_sources(raw, db):
    """KeNet words per synset, and the expressions whose tr a known build step gives."""
    import inventory
    info = inventory.rebuild(os.path.abspath(raw), REPO)
    kenet = {sid: {w.lower() for w in v[1]} for sid, v in info['syn'].items()}
    keep = set()
    values, stage = info['expr_values'], info['expr_stage']
    hand_made = storilex_values()
    for eid, phrase, cat, tr in db.execute('SELECT id, phrase, cat, tr FROM expr'):
        k = (phrase, cat)
        if tr and k in values and values[k][0] == tr and stage.get(k, {}).get('tr'):
            keep.add(eid)
        elif tr and (phrase.lower(), tr.strip()) in hand_made:
            keep.add(eid)
    return kenet, keep


def storilex_values():
    """(phrase, Turkish) pairs that Storilex's own sheets give: every contributor
    phrase and phrase edit (a phrase can be listed more than once, under several
    categories), tools/expr_fixes.py and tools/categories.py."""
    out = set()
    with open(os.path.join(REPO, 'tools', 'contrib', 'storilex_contrib.json'), encoding='utf-8') as f:
        c = json.load(f)
    for p in c.get('phrases', []) + c.get('phrase_edits', []):
        if isinstance(p, dict) and p.get('phrase') and (p.get('meaning') or '').strip():
            out.add((p['phrase'].lower(), p['meaning'].strip()))
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    import categories
    import expr_fixes
    for k, v in expr_fixes.TR.items():
        out.add((k.split('|')[0].lower(), (v or '').strip()))
    for cat, text in categories.CATEGORIES.items():
        for line in text.strip().splitlines():
            if ' | ' in line:
                head, tr = line.rsplit(' | ', 1) if cat == 'irregular_verbs' else line.split(' | ', 1)
                out.add((re.sub(r'\s+', ' ', head.split('|')[0].strip().lower().replace('’', "'")), tr.strip()))
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('dict')
    ap.add_argument('--raw', required=True)
    ap.add_argument('--report')
    a = ap.parse_args(argv)
    hand = read_hand()
    db = sqlite3.connect(a.dict)
    kenet, keep = raw_sources(a.raw, db)
    st = apply(db, hand, kenet, keep)
    db.commit()
    if st['syn_rows_changed'] or st['expr_rows_changed']:
        db.execute('VACUUM')
    db.close()
    st['hand_rows'] = len(hand)
    print(json.dumps(st, ensure_ascii=False, indent=1))
    if a.report:
        with open(a.report, 'w', encoding='utf-8') as f:
            json.dump(st, f, ensure_ascii=False, indent=1)
    return 0


if __name__ == '__main__':
    sys.exit(main())
