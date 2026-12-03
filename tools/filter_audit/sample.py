"""Draw the judging sample of the reader filter audit.

    python3 tools/filter_audit/sample.py /tmp/hl_before.jsonl > tools/filter_audit/sample.tsv

Per filter a fixed-seed random sample of highlights (SIZES, default 25), written as TSV:
id, cat, key, context. In the context the highlighted words are in [brackets]. The id is stable
(book, sentence, filter, key and the places of the words), so score.py can tell which sampled
highlights a later run still shows.
"""
import hashlib
import json
import random
import sys
from collections import defaultdict

SIZES = {'idioms': 80, 'phrasal_verbs': 40, 'prepositional_phrases': 40, 'conjunctions': 40, 'discourse_markers': 40,
         'irregular_verbs': 30, 'confusables': 15, 'false_friends': 15, 'uk_us': 15}
DEFAULT = 25


def item_id(x):
    raw = '\t'.join([x['book'], x['sentence'], x['cat'], x['key'], json.dumps(x['spans'])])
    return hashlib.sha1(raw.encode()).hexdigest()[:12]


def context(x, width=90):
    s = x['sentence']
    out, last = [], 0
    for a, b in x['spans']:
        out.append(s[last:a])
        out.append('[' + s[a:b] + ']')
        last = b
    out.append(s[last:])
    marked = ''.join(out)
    first = marked.index('[')
    lastb = marked.rindex(']')
    lo = max(0, first - width)
    hi = min(len(marked), lastb + width)
    return ('…' if lo > 0 else '') + marked[lo:hi].replace('\t', ' ').replace('\n', ' ') + ('…' if hi < len(marked) else '')


def main(path):
    by = defaultdict(list)
    for line in open(path, encoding='utf-8'):
        x = json.loads(line)
        by[x['cat']].append(x)
    print('id\tcat\tkey\tcontext')
    for cat in sorted(by):
        rows = sorted(by[cat], key=item_id)
        rnd = random.Random('filter-audit-' + cat)
        pick = rnd.sample(rows, min(len(rows), SIZES.get(cat, DEFAULT)))
        for x in pick:
            print(f"{item_id(x)}\t{cat}\t{x['key']}\t{context(x)}")


if __name__ == '__main__':
    main(sys.argv[1])
