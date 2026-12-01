"""Checks the own dictionary's AI draft senses (own_word, reviewed = 0) of the
most frequent words against Wiktionary (tools/data/wiktionary_en_senses.jsonl.gz,
tools/data/wiktionary_tr_register.json.gz; see tools/own_dict/wiktionary_senses.py).

Each draft sense gets one verdict:
  agree    one of its Turkish words is a Wiktionary translation of the word
           (same word, or the same stem of at least 5 letters), and none of
           its Turkish words is labelled archaic, obsolete, dialectal or vulgar
  flag     a Turkish word is labelled like that in the Turkish Wiktionary, or
           is vulgar (meaning_cleanup.VULGAR), or nearly unused in Turkish
  unknown  Wiktionary has no Turkish for it either way (a person decides)
and each word gets the Wiktionary senses with Turkish that no draft sense
covers ("missing"), first three Wiktionary senses only.

  python3 tools/own_dict/review/checks/wiktionary_check.py assets/dict.db <out.jsonl> [tr_full.txt] [start end]

start/end: the frequency ranks to check (default 0 5000; 5000 10000 for the
next words, whose Wiktionary senses are in the same data).

Reads only; writes one JSON line per word.
"""
import gzip
import json
import os
import re
import sqlite3
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
sys.path.insert(0, os.path.join(TOOLS, 'own_dict', 'fixes'))
from meaning_cleanup import VULGAR, KEEP_EN, TrFreq  # noqa: E402

EN = os.path.join(TOOLS, 'data', 'wiktionary_en_senses.jsonl.gz')
TR = os.path.join(TOOLS, 'data', 'wiktionary_tr_register.json.gz')
TOP = 5000
STRONG = {'vulgar', 'offensive', 'derogatory', 'slur'}
COMMON = 500  # OpenSubtitles hits from which a word is in use whatever its label
RARE_DRAFT = 5  # an AI draft word with fewer hits is nearly unused
BAD_TR = {'archaic', 'obsolete', 'dialectal', 'vulgar', 'offensive', 'derogatory', 'slur', 'Ottoman-Turkish'}


def low(s):
    return s.replace('I', 'ı').replace('İ', 'i').lower()


def terms(s):
    s = re.sub(r'\([^)]*\)', ' ', low(s))
    return [t.strip(' .!?') for t in re.split(r'[,;/]', s) if t.strip(' .!?')]


def stem_match(a, b):
    if a == b:
        return True
    wa, wb = a.split(), b.split()
    # "-dığında" and "-dığı zaman" are not compared by stem: too short to tell.
    if len(wa) == 1 and len(wb) == 1 and len(a) >= 5 and len(b) >= 5:
        return a[:5] == b[:5]
    return a in wb or b in wa


def bad_turkish(t, reg, freq=None):
    """Register labels that make a Turkish word unfit as a main meaning. A label
    counts only when every sense of the Turkish word carries it ("haçan": all
    dialectal; "kıç" has a plain sense too), and "archaic" or "dialectal" only
    when subtitles hardly use the word (the Turkish Wiktionary labels "makarna"
    obsolete in one of its one senses, yet everyone says it)."""
    out = set()
    for w in [t] + (t.split() if ' ' in t else []):
        r = reg.get(w)
        if not r:
            continue
        for tag, n in r['t'].items():
            if tag not in BAD_TR or n < r['n']:
                continue
            if tag in STRONG or (freq is not None and freq.word(w) < COMMON):
                out.add(tag)
    return sorted(out)


def main(db_path, out_path, freq_path=None, start=0, end=TOP):
    db = sqlite3.connect(db_path)
    wf = [w for w, _ in sorted(db.execute('SELECT word, n FROM wfreq'), key=lambda r: -r[1])][start:end]
    wk = {}
    with gzip.open(EN, 'rt', encoding='utf-8') as f:
        for line in f:
            j = json.loads(line)
            wk.setdefault(j['w'], []).append(j)
    with gzip.open(TR, 'rt', encoding='utf-8') as f:
        reg = json.load(f)
    freq = TrFreq(freq_path) if freq_path else None
    rows = []
    for w in wf:
        r = db.execute('SELECT senses, reviewed, status FROM own_word WHERE word=?', (w,)).fetchone()
        if not r or r[1] == 1:
            continue
        senses = json.loads(r[0])
        entries = wk.get(w, [])
        wtr = [(low(t['w']), t['s'], t['t']) for e in entries for t in e['tr']]
        wtr_terms = {t for t, _, tags in wtr if not set(tags) & BAD_TR}
        out_s = []
        covered = set()
        for i, s in enumerate(senses):
            # Hamit already decided it (tools/own_dict/review/apply_review.py).
            if s.get('rv') or s.get('rej'):
                continue
            ts = terms(str(s.get('tr', '')))
            why = []
            for t in ts:
                b = bad_turkish(t, reg, freq)
                if b:
                    why.append(f'{t}: {"/".join(b)}')
                if w not in KEEP_EN and any(x in VULGAR for x in t.split()):
                    why.append(f'{t}: kaba')
                if freq:
                    h = freq.term(t)
                    if h and h[1] == 1 and h[0] < RARE_DRAFT:
                        why.append(f'{t}: Türkçede neredeyse kullanılmıyor')
            hits = [x for t in ts for x in wtr_terms if stem_match(t, x)]
            covered.update(hits)
            # A name ("John, Yahya", "özel isim") is left to the name rules of the app.
            name = s.get('pos') == 'özel isim' or str(s.get('tr', ''))[:1].isupper()
            verdict = 'flag' if why else ('agree' if hits and not name else 'unknown')
            out_s.append({'i': i, 'pos': s.get('pos', ''), 'tr': s.get('tr', ''), 'en': s.get('en', ''),
                          'ex': s.get('ex', ''), 'ex_tr': s.get('ex_tr', ''), 'v': verdict, 'why': why, 'wk': sorted(set(hits))[:4]})
        # Wiktionary senses with Turkish that no draft sense covers.
        missing = []
        # A word Hamit reviewed had its missing senses offered already.
        for e in ([] if any(s.get('rv') or s.get('rej') for s in senses) else entries):
            first = [x['g'] for x in e['s'][:3] if not set(x['t']) & {'archaic', 'obsolete', 'rare', 'dated', 'vulgar'}]
            for g in first:
                ts = [low(t['w']) for t in e['tr'] if t['s'] and (t['s'][:40].lower() in g.lower() or g.lower()[:40] in t['s'].lower())]
                ts = [t for t in ts if t not in covered and not bad_turkish(t, reg, freq)]
                if ts:
                    missing.append({'pos': e['p'], 'g': g, 'tr': ts[:4]})
        rows.append({'w': w, 'senses': out_s, 'missing': missing[:3], 'has_wk': bool(wtr)})
    with open(out_path, 'w', encoding='utf-8') as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False) + '\n')
    from collections import Counter
    c = Counter(s['v'] for r in rows for s in r['senses'])
    print('words', len(rows), 'senses', dict(c), 'words with missing senses', sum(1 for r in rows if r['missing']))


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None,
         *(int(x) for x in sys.argv[4:6]))
