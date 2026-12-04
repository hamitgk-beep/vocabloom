#!/usr/bin/env python3
"""Compares a freshly built tr_en.db with the shipped one, table by table (read-only).

  python3 -I tools/lexicon_provenance/compare_tr_en.py SHIPPED.db FRESH.db

tr_en.db was built on 2026-11-19 by .github/workflows/tr-en-data.yml from
downloads whose dates and checksums were not kept (kaikki.org Turkish
Wiktionary, FrequencyWords tr_full.txt, Tatoeba per-language exports). The
workflow tr-en-sources.yml downloads them again, records each file's SHA-256,
builds FRESH.db the same way and runs this script. A table that is equal in
both can be credited to those exact downloads; one that differs means the
sources changed since and the table would have to be rebuilt to name a
version.

Compared:
  * lemma.senses, only the Wiktionary senses (entries without an "s" tag;
    the others are added later from dict.db and the contributor sheet),
  * lemma.rank (FrequencyWords),
  * form (Wiktionary forms kept by the frequency list),
  * ctx and ctxn (counts from Tatoeba pairs).
Prints JSON: for each table, rows in each file and how many differ.
"""
import json
import sqlite3
import sys


def wikt_senses(db):
    out = {}
    for word, senses in db.execute('SELECT word, senses FROM lemma'):
        s = [x for x in json.loads(senses) if 's' not in x]
        if s:
            out[word] = json.dumps(s, sort_keys=True, ensure_ascii=False)
    return out


def table(db, sql):
    return {tuple(r[:-1]): r[-1] for r in db.execute(sql)}


QUERIES = {
    'lemma_rank': 'SELECT word, rank FROM lemma',
    'form': "SELECT form, lemma, 1 FROM form",
    'ctx': 'SELECT lemma, g, word, n FROM ctx',
    'ctxn': 'SELECT lemma, g, n FROM ctxn',
}


def diff(a, b):
    keys = set(a) | set(b)
    bad = sum(1 for k in keys if a.get(k) != b.get(k))
    return {'shipped': len(a), 'fresh': len(b), 'differ': bad, 'equal': bad == 0}


def compare(shipped, fresh):
    out = {'lemma_senses_wiktionary': diff(wikt_senses(shipped), wikt_senses(fresh))}
    for name, sql in QUERIES.items():
        out[name] = diff(table(shipped, sql), table(fresh, sql))
    return out


def main():
    a, b = (sqlite3.connect(f'file:{p}?mode=ro', uri=True) for p in sys.argv[1:3])
    print(json.dumps(compare(a, b), indent=1))


if __name__ == '__main__':
    main()
