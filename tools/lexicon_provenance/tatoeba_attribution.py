#!/usr/bin/env python3
"""Tatoeba sentence ids, authors and licences for the example sentences in
dict.db (exs) and tr_en.db (ex). REMEDIATION_PLAN.md #5.

  python3 -I tools/lexicon_provenance/tatoeba_attribution.py collect \
      --detailed eng_sentences_detailed.tsv --detailed tur_sentences_detailed.tsv \
      --links tur-eng_links.tsv --cc0 sentences_CC0.csv \
      --dict assets/dict.db --tr-en assets/tr_en.db --out tools/data/tatoeba_attribution.jsonl.gz

Runs on GitHub (.github/workflows/lexicon-sources.yml): tatoeba.org is not
reachable from every machine. The databases are only read.

For every dictionary example that is not a Storilex contribution it looks for
the Tatoeba pair whose English AND Turkish text are exactly the same (no
similarity matching). tr_en.db rows also keep their stored Turkish sentence
id. When several pairs have the same two texts the lowest ids are taken (the
same sentence entered twice; both carry the same text, so the credit is for
the sentence that came first). An example without such a pair is written
nowhere: tools/lexicon_provenance/apply_sources.py then leaves it out of the
next dictionary.

Licence: "CC0-1.0" when the sentence is in the CC0 export, otherwise the
Tatoeba export licence "CC-BY-2.0-FR" (https://tatoeba.org/downloads). A
sentence without an owner keeps "u": null; nothing is made up.

Output, one JSON line per matched example:
  {"db": "dict"|"tr_en", "h": text hash, "en": [id, user, licence], "tr": [id, user, licence]}
h = sha1(english + "\\t" + turkish)[:16], so the file holds no sentence text.
"""
import argparse
import gzip
import hashlib
import json
import os
import sqlite3
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))


def text_hash(en, tr):
    return hashlib.sha1(f'{en}\t{tr}'.encode('utf-8')).hexdigest()[:16]


def _rows(path):
    with open(path, encoding='utf-8', newline='') as f:
        for line in f:
            yield line.rstrip('\n').split('\t')


def read_sentences(paths, langs=('eng', 'tur')):
    """sentences_detailed: id, lang, text, username, added, modified."""
    out = {}
    for p in paths:
        for r in _rows(p):
            if len(r) >= 3 and r[1] in langs:
                user = r[3] if len(r) > 3 and r[3] not in ('', '\\N') else None
                out[int(r[0])] = (r[1], r[2], user)
    return out


def read_cc0(path):
    if not path:
        return set()
    return {int(r[0]) for r in _rows(path) if r and r[0].isdigit()}


def pair_index(sent, links_path, cc0):
    """(english text, turkish text) -> [(en_id, tr_id)] sorted; tr_id -> [en_id]."""
    by_text = defaultdict(set)
    by_tr = defaultdict(set)
    for r in _rows(links_path):
        if len(r) < 2 or not (r[0].isdigit() and r[1].isdigit()):
            continue
        a, b = int(r[0]), int(r[1])
        sa, sb = sent.get(a), sent.get(b)
        if not sa or not sb:
            continue
        if sa[0] == 'eng' and sb[0] == 'tur':
            en, tr = a, b
        elif sa[0] == 'tur' and sb[0] == 'eng':
            en, tr = b, a
        else:
            continue
        by_text[(sent[en][1], sent[tr][1])].add((en, tr))
        by_tr[tr].add(en)
    return by_text, by_tr


def contrib_pairs(repo):
    sys.path.insert(0, HERE)
    from inventory import contrib_index
    return contrib_index(repo)[1]


def _who(sent, cc0, sid):
    return [sid, sent[sid][2], 'CC0-1.0' if sid in cc0 else 'CC-BY-2.0-FR']


def collect(sent, by_text, cc0, dict_rows, tr_en_rows, contrib):
    """dict_rows: (key, en, tr); tr_en_rows: (lemma, tr, en, tr_id or None)."""
    out, st = [], Counter()
    done = set()
    for _key, en, tr in dict_rows:
        if (en, tr) in contrib:
            st['dict_contrib'] += 1
            continue
        hits = sorted(by_text.get((en, tr), ()))
        if not hits:
            st['dict_unmatched'] += 1
            continue
        st['dict_matched'] += 1
        st['dict_ambiguous'] += len(hits) > 1
        h = text_hash(en, tr)
        if ('dict', h) not in done:
            done.add(('dict', h))
            out.append({'db': 'dict', 'h': h, 'en': _who(sent, cc0, hits[0][0]), 'tr': _who(sent, cc0, hits[0][1])})
    for _lemma, tr, en, tid in tr_en_rows:
        if tid is None:
            st['tr_en_contrib'] += 1
            continue
        hits = sorted(p for p in by_text.get((en, tr), ()) if p[1] == tid)
        if not hits:
            st['tr_en_unmatched'] += 1
            continue
        st['tr_en_matched'] += 1
        h = text_hash(en, tr)
        if ('tr_en', h) not in done:
            done.add(('tr_en', h))
            out.append({'db': 'tr_en', 'h': h, 'en': _who(sent, cc0, hits[0][0]), 'tr': _who(sent, cc0, hits[0][1])})
    for r in out:
        for side in ('en', 'tr'):
            st[f'{side}_{r[side][2]}'] += 1
            st[f'{side}_no_user'] += r[side][1] is None
    return out, dict(st)


def ro(path):
    return sqlite3.connect(f'file:{os.path.abspath(path)}?mode=ro', uri=True)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('cmd', choices=['collect'])
    ap.add_argument('--detailed', action='append', required=True)
    ap.add_argument('--links', required=True)
    ap.add_argument('--cc0')
    ap.add_argument('--dict', default='assets/dict.db')
    ap.add_argument('--tr-en', default='assets/tr_en.db')
    ap.add_argument('--repo', default='.')
    ap.add_argument('--out', required=True)
    a = ap.parse_args(argv)
    sent = read_sentences(a.detailed)
    cc0 = read_cc0(a.cc0)
    by_text, _ = pair_index(sent, a.links, cc0)
    d, t = ro(a.dict), ro(a.tr_en)
    out, st = collect(sent, by_text, cc0, d.execute('SELECT key, en, tr FROM exs').fetchall(),
                      t.execute('SELECT lemma, tr, en, id FROM ex').fetchall(), contrib_pairs(a.repo))
    st['sentences_read'] = len(sent)
    st['cc0_ids'] = len(cc0)
    st['pairs'] = sum(len(v) for v in by_text.values())
    with gzip.open(a.out, 'wt', encoding='utf-8') as f:
        for r in sorted(out, key=lambda r: (r['db'], r['h'])):
            f.write(json.dumps(r, ensure_ascii=False, separators=(',', ':')) + '\n')
    print(json.dumps(st, indent=1, sort_keys=True))
    return st


if __name__ == '__main__':
    main()
