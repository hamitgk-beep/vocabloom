"""Takes wrong, archaic and vulgar Turkish meanings out of the word meanings
(`ft`) and the WordNet sense meanings (`syn.tr`), and stores how often each
WordNet sense of a word is used (`sfreq`), so the word panel can list the
common senses first ("behind": "geride, arkada" before "popo").

Why: "when" showed "haçan" (an Ottoman word nobody uses) as its second
meaning, "behind" showed "popo, kıç, göt". Both came from the sources, not
from the app:

  * damdafayton/eng-tur-dictionary (tools/main_meanings.py, the helper
    source after Wiktionary) is full of Ottoman, dialect and Azeri words
    ("haçan", "hemişe", "yakşı", "pekmen" for million).
  * a WordNet sense's Turkish belongs to the whole synset: the "buttocks"
    synset holds behind, ass, arse, seat, can, tail ..., so the "göt" that
    fits "arse" was shown for "behind", "seat" and "can" too.

Two steps; `apply` only reads the decision list, so it gives the same result
on any copy of the dictionary and running it again changes nothing.

  python3 tools/own_dict/fixes/meaning_cleanup.py find assets/dict.db <tr_full.txt>
      writes tools/own_dict/fixes/meaning_cleanup.tsv (every meaning taken out,
      with the reason) and tools/data/semcor_counts.tsv.gz.
      <tr_full.txt>: FrequencyWords, OpenSubtitles 2018 Turkish (CC BY-SA 4.0),
      github.com/hermitdave/FrequencyWords content/2018/tr/tr_full.txt; the
      same list tools/tr_en uses to rank Turkish words. The SemCor counts come
      from WordNet 3.0 (nltk "wordnet" corpus, lemma.count()).
  python3 tools/own_dict/fixes/meaning_cleanup.py apply assets/dict.db

Rules of `find` (nothing else is touched; own_word / own_expr stay as they are):

  1. Vulgar Turkish words (VULGAR) are taken out of every word except the
     English words that are themselves vulgar or offensive (KEEP_EN: "shit",
     "whore" ...), where they are the honest translation. In a WordNet sense
     they stay only when every word of the synset is in KEEP_EN. A word whose
     only meaning is vulgar keeps it.
  2. For the 5,000 most frequent English words (wfreq), a meaning that only
     damdafayton gives (not Wiktionary, not the word's own-dictionary draft,
     not one of its WordNet senses) is taken out when it is practically never
     used in Turkish: fewer than RARE_BELOW hits for its rarest word in
     OpenSubtitles (verbs counted by stem, other words with their suffixes;
     in a meaning of several words, fewer than RARE_IN_PHRASE).
"""
import bisect
import gzip
import itertools
import json
import os
import re
import sqlite3
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(os.path.dirname(HERE))
TSV = os.path.join(HERE, 'meaning_cleanup.tsv')
SEMCOR = os.path.join(TOOLS, 'data', 'semcor_counts.tsv.gz')
TOP = 5000
RARE_BELOW = 20
RARE_IN_PHRASE = 5

VULGAR = set('''
göt götü götünü götlek götveren sik sikmek sikiş sikişmek sikik sikici siktir siktiğim siktiğimin sikindirik
siktiriboktan yarak yarrak taşak taşşak taşaklı taşaklar amcık orospu orospuluk kahpe kahpelik piç piçlik piçler
pezevenk pezevenklik gavat ibne puşt yavşak kaltak sürtük bok boktan boklu sıçmak sıçkı sıçayım sıçıyım sıçtık sıçma
homo
'''.split())

# English words that are themselves vulgar or offensive: their vulgar Turkish stays.
KEEP_EN = set('''
arse ass asshole arsehole bastard bastardize bastardy baseborn unfathered adulterine illegitimacy misbegotten
bitch bollocks cunt quim twat pussy dick dickhead prick pecker hard-on fag faggot poof sodomite catamite
fuck fuckable fucker fuckhead fucking fuckshit motherfucker motherfucking shit shitty crap turd
slut whore whoredom harlot harlotry hussy trollop trull ho hooker
pimp procurer procuress pander ponce soutaneur bootlick bootlicker ballsy
'''.split())


def _terms(line):
    return [x.strip() for x in re.split(r'[,;]', line) if x.strip()]


def _vulgar(term):
    # Case kept on purpose: "Homo cinsi" (the genus) is not the slur "homo".
    return any(t in VULGAR for t in re.findall(r'[^\W\d_]+', term))


def _clean_line(line, drop):
    """[line] without the terms in [drop] (lower case), joined as before."""
    keep = [t for t in _terms(line) if t.lower() not in drop]
    return ', '.join(keep)


class TrFreq:
    """Hits of Turkish words in OpenSubtitles, with their suffixes."""

    def __init__(self, path):
        cnt = {}
        with open(path, encoding='utf-8') as f:
            for line in f:
                p = line.split()
                if len(p) == 2 and p[1].isdigit():
                    cnt[p[0]] = cnt.get(p[0], 0) + int(p[1])
        self.keys = sorted(cnt)
        self.acc = list(itertools.accumulate(cnt[k] for k in self.keys))

    def prefix(self, s):
        i = bisect.bisect_left(self.keys, s)
        j = bisect.bisect_left(self.keys, s + '￿')
        if j <= i:
            return 0
        return self.acc[j - 1] - (self.acc[i - 1] if i else 0)

    def word(self, w):
        # "silkmek" is rarely written as an infinitive: count "silk..." instead.
        if len(w) > 5 and (w.endswith('mek') or w.endswith('mak')):
            return self.prefix(w[:-3])
        return self.prefix(w)

    def term(self, t):
        """(hits of the rarest word of [t], number of words), or None when it has
        no letters ("-de"). Labels in brackets ("(telli çalgılarda) köprü") do not
        count, and "â, î, û" are read as subtitles write them ("rüzgârsız")."""
        t = re.sub(r'\([^)]*\)', ' ', t.lower()).translate(str.maketrans('âîû', 'aiu'))
        words = [x for x in re.split(r'[\s/]+', t) if x.isalpha()]
        return (min(self.word(x) for x in words), len(words)) if words else None


def semcor_counts(db):
    """(lemma, syn_id, count) for every WordNet sense SemCor saw at least once.
    syn ids follow the WordNet data files (tools/build_dict.py load_wordnet):
    noun, verb, adjective (with satellites), adverb, each by offset."""
    from nltk.corpus import wordnet as wn
    order = []
    for p in ('n', 'v', 'a', 'r'):
        ss = [s for s in wn.all_synsets() if s.pos() in ('a', 's')] if p == 'a' else list(wn.all_synsets(p))
        order += sorted(ss, key=lambda s: s.offset())
    n = db.execute('SELECT count(*) FROM syn').fetchone()[0]
    assert len(order) == n, (len(order), n)
    for sid in (1, n // 2, n):  # the ids must still line up with the dictionary
        assert order[sid - 1].definition()[:30] in db.execute('SELECT gloss FROM syn WHERE id=?', (sid,)).fetchone()[0]
    out = []
    for lemma, sid in db.execute('SELECT lemma, syn_id FROM sense'):
        k = sum(l.count() for l in order[sid - 1].lemmas() if l.name().replace('_', ' ').lower() == lemma.lower())
        if k:
            out.append((lemma, sid, k))
    return sorted(out)


def find(db_path, freq_path):
    sys.path.insert(0, TOOLS)
    import main_meanings as mm

    db = sqlite3.connect(db_path)
    freq = TrFreq(freq_path)
    wf = sorted(db.execute('SELECT word, n FROM wfreq'), key=lambda r: -r[1])
    top = {w for w, _ in wf[:TOP]}
    src = {}
    with gzip.open(mm.DATA, 'rt', encoding='utf-8') as f:
        for line in f:
            j = json.loads(line)
            src[j['w']] = j
    own = {w: ' '.join(str(s.get('tr', '')) for s in json.loads(js)).lower()
           for w, js in db.execute('SELECT word, senses FROM own_word')}
    lemmas = {}
    sense_tr = {}
    for lemma, sid, tr in db.execute('SELECT x.lemma, x.syn_id, s.tr FROM sense x JOIN syn s ON s.id = x.syn_id'):
        lemmas.setdefault(sid, []).append(lemma)
        if tr:
            sense_tr.setdefault(lemma, set()).update(t.lower() for t in json.loads(tr))

    rows = []
    for w, tr in db.execute('SELECT word, tr FROM ft ORDER BY word'):
        lines = json.loads(tr)
        all_terms = [t for line in lines for t in _terms(line)]
        wk = {(mm._clean(x, w) or '').lower() for g in src.get(w, {}).get('wk', []) for x in mm._terms(g)}
        drop = []
        for t in all_terms:
            tl = t.lower()
            if w not in KEEP_EN and _vulgar(t):
                drop.append((t, 'vulgar', ''))
                continue
            if w in top and tl not in wk and tl not in own.get(w, '') and tl not in sense_tr.get(w, ()):
                h = freq.term(t)
                # A longer explanation ("camlı ve raflı dolap") may hold a rare
                # inflected word; only one with a word nobody uses goes.
                if h is not None and h[0] < (RARE_BELOW if h[1] == 1 else RARE_IN_PHRASE):
                    drop.append((t, 'rare', f'tr_hits={h[0]}'))
        if drop and len({d[0].lower() for d in drop}) >= len({t.lower() for t in all_terms}):
            # Nothing would be left: keep the word's meanings, list them for a person.
            drop = [(t, 'kept_only_meaning:' + r, d) for t, r, d in drop]
        for t, r, d in drop:
            rows.append(('ft', w, t, r, d))

    for sid, tr in db.execute("SELECT id, tr FROM syn WHERE tr IS NOT NULL AND tr != '[]' ORDER BY id"):
        ls = lemmas.get(sid, [])
        if all(l in KEEP_EN for l in ls):
            continue
        for t in json.loads(tr):
            if _vulgar(t):
                rows.append(('syn', str(sid), t, 'vulgar', 'synset: ' + ', '.join(ls[:6])))

    with open(TSV, 'w', encoding='utf-8') as f:
        f.write('table\tkey\tterm\treason\tdetail\n')
        for r in rows:
            f.write('\t'.join(r) + '\n')
    counts = semcor_counts(db)
    with gzip.open(SEMCOR, 'wt', encoding='utf-8') as f:
        for lemma, sid, k in counts:
            f.write(f'{lemma}\t{sid}\t{k}\n')
    from collections import Counter
    print('decisions', len(rows), Counter((r[0], r[3]) for r in rows))
    print('semcor senses', len(counts))


def apply(db_path):
    db = sqlite3.connect(db_path)
    ft_drop, syn_drop = {}, {}
    with open(TSV, encoding='utf-8') as f:
        next(f)
        for line in f:
            table, key, term, reason, _ = line.rstrip('\n').split('\t')
            if reason.startswith('kept_only_meaning'):
                continue
            (ft_drop if table == 'ft' else syn_drop).setdefault(key, set()).add(term.lower())
    changed_words = removed = lines_gone = 0
    for w, drop in ft_drop.items():
        r = db.execute('SELECT tr FROM ft WHERE word=?', (w,)).fetchone()
        if not r:
            continue
        old = json.loads(r[0])
        new = [x for x in (_clean_line(line, drop) for line in old) if x]
        if new != old:
            changed_words += 1
            removed += sum(len(_terms(x)) for x in old) - sum(len(_terms(x)) for x in new)
            lines_gone += len(old) - len(new)
            db.execute('UPDATE ft SET tr=? WHERE word=?', (json.dumps(new, ensure_ascii=False), w))
    syn_changed = 0
    for sid, drop in syn_drop.items():
        r = db.execute('SELECT tr FROM syn WHERE id=?', (int(sid),)).fetchone()
        if not r or not r[0]:
            continue
        old = json.loads(r[0])
        new = [t for t in old if t.lower() not in drop]
        if new != old:
            syn_changed += 1
            db.execute('UPDATE syn SET tr=? WHERE id=?', (json.dumps(new, ensure_ascii=False), int(sid)))
    db.execute('CREATE TABLE IF NOT EXISTS sfreq(lemma TEXT, syn_id INTEGER, n INTEGER, PRIMARY KEY(lemma, syn_id))')
    db.execute('DELETE FROM sfreq')
    with gzip.open(SEMCOR, 'rt', encoding='utf-8') as f:
        db.executemany('INSERT INTO sfreq VALUES (?,?,?)',
                       [(a, int(b), int(c)) for a, b, c in (l.rstrip('\n').split('\t') for l in f)])
    db.commit()
    print('ft words changed', changed_words, 'meanings removed', removed, 'lines emptied', lines_gone,
          '| syn senses changed', syn_changed,
          '| sfreq rows', db.execute('SELECT count(*) FROM sfreq').fetchone()[0])
    db.execute('VACUUM')
    db.close()


if __name__ == '__main__':
    if len(sys.argv) >= 4 and sys.argv[1] == 'find':
        find(sys.argv[2], sys.argv[3])
    elif len(sys.argv) >= 3 and sys.argv[1] == 'apply':
        apply(sys.argv[2])
    else:
        print(__doc__)
        sys.exit(2)
