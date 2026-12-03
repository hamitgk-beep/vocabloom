#!/usr/bin/env python3
"""Takes the damdafayton/eng-tur-dictionary meanings out of the shipped
dictionaries. Its licence is not proven (no licence file, data origin unknown:
docs/lexicon_provenance/LICENSE_AUDIT.md, section 1), so it may not ship in a
paid app. Hamit asked for it on 2026-12-02 ("Evet başla").

  python3 -I tools/lexicon_provenance/drop_damdafayton.py assets/dict.db assets/tr_en.db

  * dict.db ft (word -> Turkish meaning lines): a row that the build input
    (tools/data/main_meanings.jsonl.gz) still reproduces is rebuilt from the
    Wiktionary part alone (main_meanings.merged(word, wk, [])), so damdafayton
    no longer adds terms or picks the first line. A row changed after the build
    (tools/own_dict/fixes) keeps its lines minus the terms only damdafayton
    gives. A row left with nothing is removed.
  * tr_en.db lemma senses marked "fd" (tools/tr_en/add_reverse.py: a Turkish
    word -> the English words whose first two ft terms it is): each English
    word stays only if the Turkish word is still among its first two ft terms.
    A group left empty is removed, and a Turkish word left with no sense too.

Nothing new is written: only damdafayton's terms go. Running it again changes
nothing. On Hamit's request (2026-12-03) the "dm" lists were then taken out of
the build input too, so this step cannot be run again from scratch (the
history of tools/data/main_meanings.jsonl.gz before that date has them).
"""
import gzip
import json
import os
import re
import sqlite3
import sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(REPO, 'tools'))
import main_meanings as mm  # noqa: E402

TR_WORD = re.compile(r"[a-zçğıöşüâîû]+(?: [a-zçğıöşüâîû]+)?")


def low(s):
    return s.replace('I', 'ı').replace('İ', 'i').lower()


def clean_ft(d):
    data = {}
    with gzip.open(mm.DATA, 'rt', encoding='utf-8') as f:
        for line in f:
            j = json.loads(line)
            data[j['w']] = j
    st = {'rows': 0, 'rebuilt': 0, 'filtered': 0, 'unchanged': 0, 'removed': 0, 'terms_before': 0, 'terms_after': 0}
    removed = []
    for word, tr in d.execute('SELECT word, tr FROM ft').fetchall():
        st['rows'] += 1
        lines = json.loads(tr)
        j = data.get(word, {})
        wk, dm = j.get('wk', []), j.get('dm', [])
        if dm and mm.merged(word, wk, dm) == lines:
            new = mm.merged(word, wk, [])
            kind = 'rebuilt'
        else:
            wkset = {t.lower() for g in wk for t in (mm._clean(x, word) for x in mm._terms(g)) if t}
            dmset = {t.lower() for t in (mm._clean(x, word) for x in dm) if t}
            new = []
            for line in lines:
                keep = [t for t in mm._terms(line) if t.lower() in wkset or t.lower() not in dmset]
                if keep:
                    new.append(', '.join(keep))
            kind = 'filtered'
        st['terms_before'] += sum(len(mm._terms(x)) for x in lines)
        st['terms_after'] += sum(len(mm._terms(x)) for x in new)
        if new == lines:
            st['unchanged'] += 1
        elif not new:
            d.execute('DELETE FROM ft WHERE word = ?', (word,))
            st['removed'] += 1
            removed.append(word)
        else:
            d.execute('UPDATE ft SET tr = ? WHERE word = ?', (json.dumps(new, ensure_ascii=False), word))
            st[kind] += 1
    return st, removed


def clean_reverse(d, t):
    # The same rule as add_reverse.py, on the cleaned ft.
    fd = {}
    for w, tr in d.execute('SELECT word, tr FROM ft'):
        if not re.fullmatch(r"[A-Za-z][A-Za-z' -]*", w) or len(w) < 2:
            continue
        pieces = [low(p.strip()) for s in json.loads(tr) for p in re.split(r'[,;]', s)][:2]
        for p in pieces:
            if p and TR_WORD.fullmatch(p):
                fd.setdefault(p, set()).add(w)
    st = {'fd_groups': 0, 'fd_words_before': 0, 'fd_words_after': 0, 'groups_removed': 0, 'lemmas_removed': 0}
    for word, js in t.execute('SELECT word, senses FROM lemma').fetchall():
        senses = json.loads(js)
        if not any(s.get('s') == 'fd' for s in senses):
            continue
        out = []
        for s in senses:
            if s.get('s') != 'fd':
                out.append(s)
                continue
            st['fd_groups'] += 1
            words = [w.strip() for g in s['g'] for w in g.split(';') if w.strip()]
            keep = [w for w in words if w in fd.get(word, ())]
            st['fd_words_before'] += len(words)
            st['fd_words_after'] += len(keep)
            if keep:
                out.append({**s, 'g': ['; '.join(keep)]})
            else:
                st['groups_removed'] += 1
        if out == senses:
            continue
        if out:
            t.execute('UPDATE lemma SET senses = ? WHERE word = ?', (json.dumps(out, ensure_ascii=False), word))
        else:
            t.execute('DELETE FROM lemma WHERE word = ?', (word,))
            st['lemmas_removed'] += 1
    return st


def main(dict_path, tr_en_path):
    d = sqlite3.connect(dict_path)
    t = sqlite3.connect(tr_en_path)
    st, removed = clean_ft(d)
    print('ft', st)
    print('ft rows removed:', ' '.join(sorted(removed)))
    print('tr_en', clean_reverse(d, t))
    for c in (d, t):
        c.commit()
        c.execute('VACUUM')
        c.close()


if __name__ == '__main__':
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    main(*sys.argv[1:])
