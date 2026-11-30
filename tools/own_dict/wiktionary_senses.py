"""Sense-level Turkish translations and register labels from Wiktionary
(kaikki.org Wiktextract dumps, CC BY-SA 4.0 / GFDL), to check the own
dictionary's AI drafts against (tools/own_dict/review/checks/wiktionary_check.py).

  python3 tools/own_dict/wiktionary_senses.py english <words.txt> <out.jsonl.gz>  < kaikki.org-dictionary-English.jsonl
  python3 tools/own_dict/wiktionary_senses.py turkish <out.json.gz>               < kaikki.org-dictionary-Turkish.jsonl

english: one line per (word, part of speech) of [words.txt]:
  {"w": word, "p": pos, "s": [{"g": gloss, "t": [tags]}], "tr": [{"w": turkish, "s": sense gloss or "", "t": [tags]}]}
  "s" lists the English senses in Wiktionary's order with their labels
  (vulgar, archaic, slang ...); "tr" the Turkish translations with the sense
  they translate.
turkish: {turkish word: {"n": senses, "t": {tag: senses with it}}} for Turkish
  words with at least one register label, so an archaic or vulgar Turkish
  word can be found ("haçan": obsolete).

Runs on GitHub (.github/workflows/wiktionary-senses.yml): kaikki.org is not
reachable from every machine.
"""
import gzip
import json
import sys

REGISTER = {'archaic', 'obsolete', 'dated', 'rare', 'dialectal', 'regional', 'vulgar', 'offensive', 'derogatory',
            'slang', 'colloquial', 'informal', 'euphemistic', 'pejorative', 'slur', 'ethnic', 'historical',
            'literary', 'formal', 'humorous', 'nonstandard', 'Ottoman-Turkish', 'poetic', 'childish'}


def _tags(x):
    t = set(x.get('tags') or []) | set(x.get('raw_tags') or [])
    return sorted(t & REGISTER)


def english(words_path, out_path):
    want = {w.strip() for w in open(words_path, encoding='utf-8') if w.strip()}
    n = 0
    with gzip.open(out_path, 'wt', encoding='utf-8') as out:
        for line in sys.stdin:
            try:
                e = json.loads(line)
            except ValueError:
                continue
            w = (e.get('word') or '').lower()
            if w not in want or e.get('lang_code', 'en') != 'en':
                continue
            senses = []
            tr = []
            for s in e.get('senses') or []:
                g = '; '.join(s.get('glosses') or s.get('raw_glosses') or [])
                if g:
                    senses.append({'g': g[:200], 't': _tags(s)})
                for t in s.get('translations') or []:
                    if t.get('code') == 'tr' and t.get('word'):
                        tr.append({'w': t['word'], 's': g[:120], 't': _tags(t)})
            for t in e.get('translations') or []:
                if t.get('code') == 'tr' and t.get('word'):
                    tr.append({'w': t['word'], 's': (t.get('sense') or '')[:120], 't': _tags(t)})
            if senses or tr:
                out.write(json.dumps({'w': w, 'p': e.get('pos', ''), 's': senses, 'tr': tr}, ensure_ascii=False) + '\n')
                n += 1
    print('english entries', n, 'of', len(want), 'words')


def turkish(out_path):
    res = {}
    for line in sys.stdin:
        try:
            e = json.loads(line)
        except ValueError:
            continue
        w = (e.get('word') or '').lower()
        if not w or e.get('lang_code', 'tr') != 'tr':
            continue
        r = res.setdefault(w, {'n': 0, 't': {}})
        for s in e.get('senses') or []:
            r['n'] += 1
            for t in _tags(s):
                r['t'][t] = r['t'].get(t, 0) + 1
    res = {w: r for w, r in res.items() if r['t']}
    with gzip.open(out_path, 'wt', encoding='utf-8') as f:
        json.dump(res, f, ensure_ascii=False, sort_keys=True)
    print('turkish words with a register label', len(res))


if __name__ == '__main__':
    if sys.argv[1] == 'english':
        english(sys.argv[2], sys.argv[3])
    elif sys.argv[1] == 'turkish':
        turkish(sys.argv[2])
    else:
        print(__doc__)
        sys.exit(2)
