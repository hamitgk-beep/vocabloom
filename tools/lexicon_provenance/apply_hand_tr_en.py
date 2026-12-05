#!/usr/bin/env python3
"""Puts Hamit's hand-written English meanings (tools/data/hand_tr_en.tsv.gz)
into assets/tr_en.db (Hamit, 2026-12-04, project thread "Kaynaksız sözlük
kayıtlarını çeviri için hazırla").

  python3 -I tools/lexicon_provenance/apply_hand_tr_en.py assets/tr_en.db

add_reverse.py gave 360 Turkish words a meaning from the English WordNet
through Turkish terms that an AI had filled into dict.db syn.tr. Hamit had an
AI assistant write the English of each Turkish word in that meaning; Claude
checked the answers. Each such gloss of a "wn" sense group is replaced by the
hand-written English, in a group of its own tagged "st" (shown as Storilex
contributors). A group with several glosses is split into one group per gloss
in the same order, so the flat numbering of the glosses (used by the ctx and
ctxn context counts) stays the same.

Each row's old gloss must still be there; otherwise the script stops without
writing. Running it again changes nothing.
"""
import argparse
import csv
import gzip
import io
import json
import os
import sqlite3
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
DATA = os.path.join(REPO, 'tools', 'data', 'hand_tr_en.tsv.gz')


def read_hand_tr_en(path=DATA):
    with gzip.open(path, 'rt', encoding='utf-8') as f:
        return list(csv.DictReader(io.StringIO(f.read()), delimiter='\t'))


def apply(db, rows):
    by_word = defaultdict(dict)
    for r in rows:
        i, k = map(int, r['sense'].split('.'))
        by_word[r['turkce']][(i, k)] = r
    st = Counter()
    plans = {}
    for word, edits in by_word.items():
        got = db.execute('SELECT senses FROM lemma WHERE word=?', (word,)).fetchone()
        if got is None:
            sys.exit(f'{word}: not in tr_en.db; not writing')
        senses = json.loads(got[0])
        if any(s.get('s') == 'st' and s.get('h') for s in senses):
            st['unchanged'] += 1
            continue
        out = []
        for i, s in enumerate(senses):
            mine = {k: r for (gi, k), r in edits.items() if gi == i}
            if not mine:
                out.append(s)
                continue
            if s.get('s') != 'wn':
                sys.exit(f'{word}#{i}: not a WordNet sense; not writing')
            for k, g in enumerate(s['g']):
                r = mine.get(k)
                if r is None:
                    out.append({**s, 'g': [g]})
                    continue
                if g != r['wordnet']:
                    sys.exit(f'{word}#{i}.{k}: gloss is {g!r}, the file says {r["wordnet"]!r}; not writing')
                out.append({'p': s.get('p', ''), 'g': [r['yeni_ingilizce']], 's': 'st', 'h': 1})
                st['glosses_replaced'] += 1
        plans[word] = out
    for word, out in plans.items():
        db.execute('UPDATE lemma SET senses=? WHERE word=?', (json.dumps(out, ensure_ascii=False), word))
    st['words_changed'] = len(plans)
    db.commit()
    return dict(st)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('db')
    a = ap.parse_args()
    print(apply(sqlite3.connect(a.db), read_hand_tr_en()))


if __name__ == '__main__':
    main()
