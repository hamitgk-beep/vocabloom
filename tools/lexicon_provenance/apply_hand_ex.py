#!/usr/bin/env python3
"""Puts the hand-written English examples and definitions of
tools/data/hand_examples.tsv.gz into assets/dict.db (Hamit, 2026-12-04,
project thread "Kaynaksız sözlük kayıtlarını çeviri için hazırla").

  python3 -I tools/lexicon_provenance/apply_hand_ex.py assets/dict.db

The file holds, for expressions (id E<expr id>) whose English example
sentence (expr.ex) or English definition (expr.en) had no known source, new
ones that Hamit wrote with the help of an AI assistant, without the old text
in front of them, plus a Turkish translation of each example. Column
"istenen" says what was asked for:

  * ornek: expr.ex and expr.extr become the new example and its translation.
  * aciklama: expr.en becomes the new definition; when the row has no example
    yet, the new example (and its translation) is added too.
  * A row marked BULUNAMADI (kaynak) had no usage that could be confirmed:
    its old example (expr.ex, expr.extr) is removed.

Rows that were not usable (template sentences) are not in the file; their
old values stay as they are. Each row's phrase must still be the one in the
export; otherwise the script stops without writing. Running it again
changes nothing.
"""
import argparse
import csv
import gzip
import io
import os
import sqlite3
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
DATA = os.path.join(REPO, 'tools', 'data', 'hand_examples.tsv.gz')


def read_hand_ex(path=DATA):
    with gzip.open(path, 'rt', encoding='utf-8') as f:
        return {r['id']: r for r in csv.DictReader(io.StringIO(f.read()), delimiter='\t',
                                                   quoting=csv.QUOTE_MINIMAL)}


def not_found(r):
    return r['kaynak'] == 'BULUNAMADI'


def plan(r, en, ex, extr):
    """The (en, ex, extr) a row should have after the hand values."""
    if not_found(r):
        return en, None, None
    if 'ornek' in r['istenen']:
        ex, extr = r['ex'], r['extr'] or None
    if 'aciklama' in r['istenen']:
        en = r['en']
        if not ex and r['ex']:
            ex, extr = r['ex'], r['extr'] or None
    return en, ex, extr


def apply(db, hand):
    cur = db.cursor()
    st = Counter()
    rows = {}
    for hid, r in hand.items():
        got = cur.execute('SELECT phrase, en, ex, extr FROM expr WHERE id=?', (int(hid[1:]),)).fetchone()
        if got is None or got[0] != r['ifade']:
            sys.exit(f'{hid}: phrase is {got and got[0]!r}, the file says {r["ifade"]!r}; not writing')
        rows[hid] = got
    for hid, r in hand.items():
        phrase, en, ex, extr = rows[hid]
        new = plan(r, en, ex, extr)
        if new == (en, ex, extr):
            st['unchanged'] += 1
            continue
        cur.execute('UPDATE expr SET en=?, ex=?, extr=? WHERE id=?', (*new, int(hid[1:])))
        st['removed' if not_found(r) else 'changed'] += 1
        if new[0] != en:
            st['en'] += 1
        if new[1] != ex and new[1]:
            st['ex'] += 1
    db.commit()
    return dict(st)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('db')
    a = ap.parse_args()
    db = sqlite3.connect(a.db)
    print(apply(db, read_hand_ex()))


if __name__ == '__main__':
    main()
