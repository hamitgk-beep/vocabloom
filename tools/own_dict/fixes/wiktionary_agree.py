"""Marks the AI draft senses (own_word) of the 5,000 most frequent words whose
Turkish matches a Wiktionary translation of the word ("wk": 1). The app shows
them as the word's checked meanings, first, labelled "Wiktionary ile uyumlu"
(DictDb.wiktionaryChecked); a person's check stays a separate, higher tier.
Hamit chose this on 2026-11-30 ("Uyuşanlar ayrı etiketle gösterilsin").

  python3 tools/own_dict/fixes/wiktionary_agree.py find assets/dict.db <tr_full.txt>
      runs tools/own_dict/review/checks/wiktionary_check.py and writes
      wiktionary_agree.tsv: every checked sense with its verdict (agree / flag /
      unknown), the reason of a flag and the Wiktionary words it matched.
  python3 tools/own_dict/fixes/wiktionary_agree.py apply assets/dict.db
      sets "wk": 1 on the "agree" senses (only when the sense's Turkish is still
      the one checked) and takes it off any other sense. Running it again
      changes nothing. Nothing else in the row changes.
"""
import json
import os
import sqlite3
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TSV = os.path.join(HERE, 'wiktionary_agree.tsv')
sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'review', 'checks'))


def find(db_path, freq_path):
    import wiktionary_check
    tmp = os.path.join(tempfile.mkdtemp(), 'check.jsonl')
    wiktionary_check.main(db_path, tmp, freq_path)
    with open(TSV, 'w', encoding='utf-8') as out:
        out.write('word\tsense\ttr\tverdict\twiktionary\twhy\n')
        for line in open(tmp, encoding='utf-8'):
            r = json.loads(line)
            for s in r['senses']:
                cells = [r['w'], str(s['i']), s['tr'], s['v'], ', '.join(s['wk']), '; '.join(s['why'])]
                out.write('\t'.join(c.replace('\t', ' ').replace('\n', ' ') for c in cells) + '\n')


def apply(db_path):
    agree = {}
    with open(TSV, encoding='utf-8') as f:
        next(f)
        for line in f:
            w, i, tr, v, _, _ = line.rstrip('\n').split('\t')
            if v == 'agree':
                agree.setdefault(w, {})[int(i)] = tr
    db = sqlite3.connect(db_path)
    marked = words = 0
    rows = db.execute("SELECT word, senses FROM own_word WHERE reviewed = 0").fetchall()
    for w, js in rows:
        senses = json.loads(js)
        want = agree.get(w, {})
        new = []
        for i, s in enumerate(senses):
            s = dict(s)
            if want.get(i) == str(s.get('tr', '')).replace('\t', ' ').replace('\n', ' '):
                s['wk'] = 1
                marked += 1
            else:
                s.pop('wk', None)
            new.append(s)
        if new != senses:
            words += 1
            db.execute('UPDATE own_word SET senses=? WHERE word=?', (json.dumps(new, ensure_ascii=False), w))
    db.commit()
    print('senses marked', marked, 'rows changed', words)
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
