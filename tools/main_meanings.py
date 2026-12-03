"""Main Turkish meanings of single English words, from English Wiktionary.

  * Since 2026-12-03 the Turkish translations come straight from the
    kaikki.org English Wiktionary dump (wiktextract, CC BY-SA 4.0 / GFDL):
    extract_kaikki, run on GitHub by .github/workflows/lexicon-sources.yml,
    which records the dump's date and SHA-256 in tools/data/main_meanings.source.json.
    They are grouped by sense in Wiktionary's order.
  * Before that they came from the same translations as compiled in the
    Kindle English-Turkish dictionary by Murat Uysal
    (github.com/mybottles/kindle-en-tr-dictionary). Its .mobi is labelled
    GPL v2.0+ and has no recorded version, so it is no longer used
    (docs/lexicon_provenance/REMEDIATION_PLAN.md #4); the git history of
    tools/data/main_meanings.jsonl.gz before 2026-12-03 holds that version.
  * damdafayton/eng-tur-dictionary was used as a helper until 2026-12-02.
    Its README says MIT, yet there is no licence file and its data origin is
    unknown (docs/lexicon_provenance/LICENSE_AUDIT.md), so it was taken out of
    the shipped databases (tools/lexicon_provenance/drop_damdafayton.py) and,
    on Hamit's request (2026-12-03), out of the build input as well.

The FreeDict and KeNet meanings are no longer shown: `ft` holds only
Wiktionary, and a WordNet sense keeps only the Turkish words Wiktionary also
gives for the word (so the reader can still pick the meaning that fits the
sentence). WordNet itself stays for English definitions, synonyms and
finding a word's base form.

  python3 tools/main_meanings.py extract-kaikki tools/data/main_meanings.jsonl.gz [--order-from assets/dict.db] \
      < kaikki.org-dictionary-English.jsonl
  python3 tools/main_meanings.py apply assets/dict.db      # also run by build_dict.py
  python3 tools/main_meanings.py extract <english-turkish-dictionary.mobi> OUT   # the old Kindle way, kept for reference

`apply` rewrites the `ft` table (word -> list of Turkish meanings), which the
app reads as a word's Turkish meanings everywhere (word panel, lists, quiz).
The shipped dictionary was moved to the kaikki.org input with
tools/lexicon_provenance/apply_sources.py, which keeps later fixes.
"""
import gzip
import html
import json
import os
import re
import sqlite3
import sys

DATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'data', 'main_meanings.jsonl.gz')
WORD_RE = re.compile(r"[a-z][a-z'-]*")


def extract(mobi_path, out_path):
    import mobi  # pip install mobi
    import shutil
    tmp, book = mobi.extract(mobi_path)
    s = open(book, encoding='utf-8').read()
    shutil.rmtree(tmp, ignore_errors=True)
    wk = {}
    for m in re.finditer(r'<idx:orth value="([^"]+)".*?</idx:orth>(.*?)</idx:entry>', s, re.S):
        w = html.unescape(m.group(1)).lower().strip()
        # Wiktionary paragraphs start with a part of speech ("<i>n.</i>"); the
        # others are FreeDict, which the dictionary already has.
        for _, body in re.findall(r'<p><i>([a-z]+)\.</i>(.*?)</p>', m.group(2), re.S):
            for seg in re.split(r'<i>\[.*?\]</i>', body):
                t = re.sub(r'\s+', ' ', html.unescape(re.sub('<[^>]+>', '', seg))).strip(' ;')
                if t:
                    wk.setdefault(w, []).append(t)
    with gzip.open(out_path, 'wt', encoding='utf-8') as f:
        for w in sorted(wk):
            if WORD_RE.fullmatch(w):
                f.write(json.dumps({'w': w, 'wk': wk[w]}, ensure_ascii=False) + '\n')
    print('main meanings: wiktionary', len(wk))


def order_like(word, groups, old_lines):
    """Wiktionary groups reordered so that a group whose words were on line i
    of the old meaning list comes before one first seen on a later line, and
    groups the old list did not show keep their order after them. Only the
    order is taken from old_lines, never a word."""
    pos = {}
    for i, line in enumerate(old_lines):
        for t in _terms(line):
            pos.setdefault(t.lower(), i)

    def first(ix):
        # The line of the group's first word that the old list shows: merged()
        # shows each word once, so later words of a group may sit on an
        # earlier line that another group opened.
        hits = [pos[t.lower()] for t in (_clean(x, word) for x in _terms(groups[ix])) if t and t.lower() in pos]
        return (hits[0] if hits else len(old_lines), ix)
    return [groups[i] for i in sorted(range(len(groups)), key=first)]


def extract_kaikki(lines, out_path, order_from=None):
    """Turkish translations straight from the kaikki.org English Wiktionary
    dump (wiktextract JSONL, CC BY-SA 4.0 / GFDL), instead of the Kindle
    compilation that was made from the same dump (its .mobi is GPL-labelled
    and has no recorded version: docs/lexicon_provenance/REMEDIATION_PLAN.md #4).

    One group per translated Wiktionary sense, in the dump's order, the
    Turkish words of a group joined with ", " (the format extract() wrote).
    order_from: a dict.db whose ft lines give the order of groups that were
    already shown, so that saved "ft:word#i" sense ids keep pointing at the
    same meaning; only the order is taken from it, never a word.
    Returns {'entries', 'words'} counts."""
    wk, n = {}, 0
    for line in lines:
        try:
            e = json.loads(line)
        except ValueError:
            continue
        if e.get('lang_code', 'en') != 'en':
            continue
        w = (e.get('word') or '').lower().strip()
        if not WORD_RE.fullmatch(w):
            continue
        n += 1
        groups = wk.setdefault(w, {})
        trs = []
        for s in e.get('senses') or []:
            g = '; '.join(s.get('glosses') or s.get('raw_glosses') or [])
            trs += [(t, t.get('sense') or g) for t in s.get('translations') or []]
        trs += [(t, t.get('sense') or '') for t in e.get('translations') or []]
        for t, sense in trs:
            if (t.get('lang_code') or t.get('code')) != 'tr':
                continue
            tw = re.sub(r'\s+', ' ', (t.get('word') or '')).strip()
            if tw:
                g = groups.setdefault((e.get('pos', ''), sense), [])
                if tw not in g:
                    g.append(tw)
    old = {}
    if order_from:
        con = sqlite3.connect(f'file:{os.path.abspath(order_from)}?mode=ro', uri=True)
        old = {r[0]: json.loads(r[1]) for r in con.execute('SELECT word, tr FROM ft')}
        con.close()
    out = {}
    for w, groups in wk.items():
        gs = [', '.join(v) for v in groups.values() if v]
        if not gs:
            continue
        out[w] = order_like(w, gs, old[w]) if w in old else gs
    with gzip.open(out_path, 'wt', encoding='utf-8') as f:
        for w in sorted(out):
            f.write(json.dumps({'w': w, 'wk': out[w]}, ensure_ascii=False) + '\n')
    print('main meanings: kaikki entries', n, 'words with Turkish translations', len(out))
    return {'entries': n, 'words': len(out)}


def _terms(item):
    return [x.strip() for x in re.split(r'[,;]', item) if x.strip()]


sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'qa'))
from audit_dict import FT_TAG, english_words  # noqa: E402  (same rules as the quality check)


def _clean(t, word):
    """One Turkish meaning, or None when it is not one: labels such as
    "(müzik)" or "(the ile)" are taken off; English fragments ("We sat on
    the bench"), cross references ("bkz. have") and slang marks are dropped."""
    t = re.sub(r'^(ilg|zf|s|i|f|zam|bağ|ünl|ç)\.\s*', '', t).strip()
    if re.match(r'^(arg|kaba|bkz|bakınız)\b', t, re.I) or '(bkz' in t:
        return None
    t = FT_TAG.sub('', t)
    t = re.sub(r'\((?:[a-z/ ]+|`[^)]*)\s+ile[^)]*\)', '', t)        # "(the ile)", "(for/to ile)"
    t = re.sub(r'\([^)]*\.\.\.[^)]*\)', '', t)                     # "(both ...and ...)"
    t = re.sub(r'\s+', ' ', t).strip(' ,;')
    if not t or t.lower() == word or len(t) > 60 or (t.isupper() and len(t) <= 6):
        return None
    if t.endswith('.') or english_words(t, extra={word} if len(word) > 3 else ()):
        return None
    return t


def merged(word, wk, dm):
    """Meaning lines for [word]: Wiktionary senses (the one damdafayton
    agrees with most first), then damdafayton's other words, each Turkish
    word shown once."""
    dmc = [t for t in (_clean(x, word) for x in dm) if t]
    rank = {t.lower(): i for i, t in reversed(list(enumerate(dmc[:8])))}
    groups = []
    for g in wk:
        ts = [t for t in (_clean(x, word) for x in _terms(g)) if t]
        if ts:
            groups.append(ts)

    def agreement(ix):
        hits = [rank[t.lower()] for t in groups[ix] if t.lower() in rank]
        return (min(hits) if hits else 99, ix)

    if groups and dmc:
        # Only the first line moves; the rest keep Wiktionary's order.
        first = min(range(len(groups)), key=agreement)
        if agreement(first)[0] < 3:
            groups.insert(0, groups.pop(first))
    out, seen = [], set()

    def push(ts):
        ts = [t for t in ts if t.lower() not in seen]
        for t in ts:
            seen.add(t.lower())
        if ts:
            out.append(', '.join(ts))

    for g in groups:
        push(g)
    rest = dmc
    while rest:
        push(rest[:4])
        rest = rest[4:]
    return out


def apply(db):
    if not os.path.exists(DATA):
        print('main meanings: not found, skipped')
        return
    old = {r[0] for r in db.execute('SELECT word FROM ft')}
    known = old | {r[0] for r in db.execute('SELECT DISTINCT lemma FROM sense')}
    forms = {r[0] for r in db.execute('SELECT form FROM exc')}

    def inflected(w):
        if w in forms:
            return True
        for suf, rep in [('ies', 'y'), ('es', ''), ('s', ''), ('ied', 'y'), ('ed', ''), ('ed', 'e'), ('ing', ''), ('ing', 'e'),
                         ('er', ''), ('est', '')]:
            if w.endswith(suf) and len(w) > len(suf) + 2 and (w[:-len(suf)] + rep) in known:
                return True
        return False

    ft = {}
    with gzip.open(DATA, 'rt', encoding='utf-8') as f:
        for line in f:
            j = json.loads(line)
            w = j['w']
            if w not in known and inflected(w):
                continue  # "went", "books": the reader finds them under go, book
            new = merged(w, j.get('wk', []), [])  # damdafayton not used (see above)
            if new:
                ft[w] = new
    db.execute('DELETE FROM ft')
    db.executemany('INSERT INTO ft(word, tr) VALUES (?, ?)', [(w, json.dumps(t, ensure_ascii=False)) for w, t in ft.items()])
    print('main meanings: words', len(ft), 'kept from before', len(old & set(ft)), 'new', len(set(ft) - old),
          'without a Turkish meaning now', len(old - set(ft)))

    # WordNet senses: keep only Turkish words the new sources also give.
    # A whole meaning counts at any length ("ev" for house, "su" for water); single words split out of a longer
    # meaning only from three letters on, so "ve" or "bu" does not let any sense word through.
    allowed = {w: {x.strip().lower() for line in t for x in _terms(line)}
               | {y for line in t for x in _terms(line) for y in x.lower().split() if len(y) > 2}
               for w, t in ft.items()}
    lemmas = {}
    for lemma, syn in db.execute('SELECT lemma, syn_id FROM sense'):
        lemmas.setdefault(syn, []).append(lemma)
    kept = dropped = 0
    rows = []
    for syn, tr in db.execute("SELECT id, tr FROM syn WHERE tr IS NOT NULL AND tr != '[]'").fetchall():
        ok = set()
        for l in lemmas.get(syn, []):
            ok |= allowed.get(l, set())
            if ' ' in l:
                # A compound ("golf course") is checked against its words'
                # meanings, and its English words count ("golf sahası").
                for part in l.split():
                    ok |= allowed.get(part, set()) | {part}
        terms = json.loads(tr)
        # A sense word is kept when it is one of the new meanings or is built
        # on one ("talihsiz kimse" for "talihsiz").
        keep = [t for t in terms if t.strip().lower() in ok or any(x in ok for x in t.lower().split() if len(x) > 2)]
        kept += len(keep)
        dropped += len(terms) - len(keep)
        rows.append((json.dumps(keep, ensure_ascii=False), syn))
    db.executemany('UPDATE syn SET tr = ? WHERE id = ?', rows)
    db.commit()
    print('wordnet sense meanings: kept', kept, 'dropped', dropped)


if __name__ == '__main__':
    if sys.argv[1] == 'extract-kaikki':
        order = sys.argv[sys.argv.index('--order-from') + 1] if '--order-from' in sys.argv else None
        extract_kaikki(sys.stdin, sys.argv[2], order)
    elif sys.argv[1] == 'extract':
        extract(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else DATA)
    elif sys.argv[1] == 'apply':
        con = sqlite3.connect(sys.argv[2])
        apply(con)
        con.execute('VACUUM')
        con.close()
