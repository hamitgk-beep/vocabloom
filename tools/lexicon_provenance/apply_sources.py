#!/usr/bin/env python3
"""Puts the licence-clean sources into the shipped dictionaries
(docs/lexicon_provenance/REMEDIATION_PLAN.md #4 and #5; Hamit, 2026-12-03).

  python3 -I tools/lexicon_provenance/apply_sources.py assets/dict.db assets/tr_en.db [--report out.json]

1. Word meanings (dict.db ft) come from the kaikki.org English Wiktionary dump
   (tools/data/main_meanings.jsonl.gz, made by lexicon-sources.yml with
   main_meanings.py extract-kaikki) instead of the Kindle compilation. Every
   row is rebuilt the way build_dict.py builds it (main_meanings.merged, the
   same word filter as main_meanings.apply), then the decision list of
   tools/own_dict/fixes/meaning_cleanup.py is applied again, as it was after
   the last build. WordNet sense meanings (syn.tr) are not touched.
2. Example sentences: dict.db exs and tr_en.db ex get the Tatoeba sentence
   ids, authors and licences of tools/data/tatoeba_attribution.jsonl.gz
   (columns en_id, tr_id, en_user, tr_user, en_lic, tr_lic; tr_en.db already
   had the Turkish id as "id"). Storilex contributions stay as they are. A
   Tatoeba example whose two sentences could not be found again in the
   current Tatoeba export (edited or deleted there) is left out.
   tr_en.db "fd" reverse senses keep only the English words whose first two
   ft terms still give the Turkish word (drop_damdafayton.clean_reverse).
3. meta gets the download date and SHA-256 of each source.

The app reads these tables by column name, so the new columns change nothing
for it. Running the script again changes nothing.
"""
import argparse
import gzip
import json
import os
import sqlite3
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
DATA = os.path.join(REPO, 'tools', 'data')
sys.path.insert(0, os.path.join(REPO, 'tools'))
sys.path.insert(0, HERE)
import main_meanings as mm  # noqa: E402
from tatoeba_attribution import text_hash  # noqa: E402

KAIKKI = os.path.join(DATA, 'main_meanings.jsonl.gz')
TATOEBA = os.path.join(DATA, 'tatoeba_attribution.jsonl.gz')


def read_jsonl(path):
    with gzip.open(path, 'rt', encoding='utf-8') as f:
        return [json.loads(line) for line in f if line.strip()]


def known_filter(db):
    """main_meanings.apply's rule: an inflected form ("went", "books") that is
    not itself a lemma gets no row; the reader finds it under its lemma."""
    known = {r[0] for r in db.execute('SELECT word FROM ft')} | {r[0] for r in db.execute('SELECT DISTINCT lemma FROM sense')}
    forms = {r[0] for r in db.execute('SELECT form FROM exc')}

    def keep(w):
        if w in known:
            return True
        if w in forms:
            return False
        for suf, rep in [('ies', 'y'), ('es', ''), ('s', ''), ('ied', 'y'), ('ed', ''), ('ed', 'e'), ('ing', ''),
                         ('ing', 'e'), ('er', ''), ('est', '')]:
            if w.endswith(suf) and len(w) > len(suf) + 2 and (w[:-len(suf)] + rep) in known:
                return False
        return True
    return keep


def rebuild_ft(db, entries):
    """entries: [{'w', 'wk'}]. Returns counts; the old rows are compared with
    the new ones so the report can say what changed."""
    old = {w: json.loads(t) for w, t in db.execute('SELECT word, tr FROM ft')}
    keep = known_filter(db)
    new = {}
    for j in entries:
        w = j['w']
        if not keep(w):
            continue
        wk = j.get('wk', [])
        lines = mm.merged(w, mm.order_like(w, wk, old[w]) if w in old else wk, [])
        if lines:
            new[w] = lines
    db.execute('DELETE FROM ft')
    db.executemany('INSERT INTO ft(word, tr) VALUES (?, ?)',
                   [(w, json.dumps(t, ensure_ascii=False)) for w, t in sorted(new.items())])
    st = Counter(words_before=len(old), words_after=len(new), kept=len(old.keys() & new.keys()),
                 added=len(new.keys() - old.keys()), lost=len(old.keys() - new.keys()))
    for w in old.keys() & new.keys():
        a, b = old[w], new[w]
        st['rows_identical'] += a == b
        st['lines_before'] += len(a)
        st['lines_same_position'] += sum(1 for i, x in enumerate(a) if i < len(b) and b[i] == x)
        ta = {t.lower() for x in a for t in mm._terms(x)}
        tb = {t.lower() for x in b for t in mm._terms(x)}
        st['terms_before'] += len(ta)
        st['terms_kept'] += len(ta & tb)
        st['terms_new'] += len(tb - ta)
    return dict(st), sorted(old.keys() - new.keys()), sorted(new.keys() - old.keys())


def _add_cols(db, table, cols):
    have = {r[1] for r in db.execute(f'PRAGMA table_info({table})')}
    for c, typ in cols:
        if c not in have:
            db.execute(f'ALTER TABLE {table} ADD COLUMN {c} {typ}')


def attribute_examples(d, t, rows, contrib):
    by = {(r['db'], r['h']): r for r in rows}
    st = Counter()
    _add_cols(d, 'exs', [('en_id', 'INTEGER'), ('tr_id', 'INTEGER'), ('en_user', 'TEXT'), ('tr_user', 'TEXT'),
                         ('en_lic', 'TEXT'), ('tr_lic', 'TEXT')])
    drop, upd = [], []
    for rowid, en, tr in d.execute('SELECT rowid, en, tr FROM exs').fetchall():
        if (en, tr) in contrib:
            st['dict_contrib'] += 1
            continue
        r = by.get(('dict', text_hash(en, tr)))
        if r is None:
            drop.append((rowid,))
            continue
        st['dict_attributed'] += 1
        upd.append((r['en'][0], r['tr'][0], r['en'][1], r['tr'][1], r['en'][2], r['tr'][2], rowid))
    d.executemany('UPDATE exs SET en_id=?, tr_id=?, en_user=?, tr_user=?, en_lic=?, tr_lic=? WHERE rowid=?', upd)
    d.executemany('DELETE FROM exs WHERE rowid=?', drop)
    st['dict_dropped'] = len(drop)

    _add_cols(t, 'ex', [('en_id', 'INTEGER'), ('en_user', 'TEXT'), ('tr_user', 'TEXT'), ('en_lic', 'TEXT'),
                        ('tr_lic', 'TEXT')])
    drop, upd = [], []
    for rowid, en, tr, sid in t.execute('SELECT rowid, en, tr, id FROM ex').fetchall():
        if sid is None:
            st['tr_en_contrib'] += 1
            continue
        r = by.get(('tr_en', text_hash(en, tr)))
        if r is None or r['tr'][0] != sid:
            drop.append((rowid,))
            continue
        st['tr_en_attributed'] += 1
        upd.append((r['en'][0], r['en'][1], r['tr'][1], r['en'][2], r['tr'][2], rowid))
    t.executemany('UPDATE ex SET en_id=?, en_user=?, tr_user=?, en_lic=?, tr_lic=? WHERE rowid=?', upd)
    t.executemany('DELETE FROM ex WHERE rowid=?', drop)
    st['tr_en_dropped'] = len(drop)
    return dict(st)


def source_meta(path):
    with open(path, encoding='utf-8') as f:
        j = json.load(f)
    j.pop('stats', None)
    return json.dumps(j, ensure_ascii=False, sort_keys=True)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('dict')
    ap.add_argument('tr_en')
    ap.add_argument('--report')
    a = ap.parse_args(argv)
    from inventory import contrib_index
    contrib = contrib_index(REPO)[1]
    report = {}
    d = sqlite3.connect(a.dict)
    kmeta = source_meta(KAIKKI.replace('.jsonl.gz', '.source.json'))
    done = d.execute("SELECT value FROM meta WHERE key = 'src:kaikki_en'").fetchone()
    if done and done[0] == kmeta:
        report['ft'] = 'already built from this kaikki.org dump, left as it is'
        d.close()
    else:
        st, lost, added = rebuild_ft(d, read_jsonl(KAIKKI))
        report['ft'] = st
        report['ft_lost_words'] = lost
        report['ft_added_words_sample'] = added[:200]
        d.execute("INSERT OR REPLACE INTO meta VALUES ('src:kaikki_en', ?)", (kmeta,))
        d.commit()
        d.close()
        sys.path.insert(0, os.path.join(REPO, 'tools', 'own_dict', 'fixes'))
        import meaning_cleanup
        meaning_cleanup.apply(a.dict)  # same decision list as after the last build; also VACUUMs
        d = sqlite3.connect(a.dict)
        report['ft_emptied_by_cleanup'] = [r[0] for r in d.execute("SELECT word FROM ft WHERE tr = '[]'")]
        d.execute("DELETE FROM ft WHERE tr = '[]'")
        d.commit()
        d.close()

    d, t = sqlite3.connect(a.dict), sqlite3.connect(a.tr_en)
    from drop_damdafayton import clean_reverse
    report['tr_en_reverse'] = clean_reverse(d, t)  # an "fd" English word stays only if ft still gives it
    report['examples'] = attribute_examples(d, t, read_jsonl(TATOEBA), contrib)
    meta = source_meta(TATOEBA.replace('.jsonl.gz', '.source.json'))
    d.execute("INSERT OR REPLACE INTO meta VALUES ('src:tatoeba', ?)", (meta,))
    t.execute("INSERT OR REPLACE INTO meta VALUES ('src:tatoeba', ?)", (meta,))
    for db in (d, t):
        db.commit()
        db.execute('VACUUM')
        db.close()
    print(json.dumps({k: v for k, v in report.items() if k != 'ft_added_words_sample'}, indent=1, ensure_ascii=False)[:3000])
    if a.report:
        with open(a.report, 'w', encoding='utf-8') as f:
            json.dump(report, f, indent=1, ensure_ascii=False)
    return report


if __name__ == '__main__':
    main()
