"""Score the reader filter audit: precision per filter before and after a change.

    python3 tools/filter_audit/score.py /tmp/hl_before.jsonl /tmp/hl_after.jsonl
    python3 tools/filter_audit/score.py /tmp/ho_before.jsonl /tmp/ho_after.jsonl tools/filter_audit/holdout_sample.tsv

labels.tsv holds the judged sample (sample.py); holdout_sample.tsv the check on three books the rules were not made on: ok=1 when the highlight is right. For each filter:
  before  = right / judged (all judged highlights were shown before)
  after   = right and still shown / still shown
  kept    = right and still shown / right   (how many right highlights the change kept)
  count   = highlights in the books, before -> after
"""
import json
import sys
from collections import Counter, defaultdict

sys.path.insert(0, __file__.rsplit('/', 1)[0])
from sample import item_id  # noqa: E402


def load(path):
    ids, count = set(), Counter()
    for line in open(path, encoding='utf-8'):
        x = json.loads(line)
        ids.add(item_id(x))
        count[x['cat']] += 1
    return ids, count


def main(before_path, after_path, labels='tools/filter_audit/labels.tsv'):
    _, cb = load(before_path)
    after, ca = load(after_path)
    s = defaultdict(lambda: [0, 0, 0, 0])  # judged, right, shown after, right and shown after
    lines = list(open(labels, encoding='utf-8'))
    head = lines[0].rstrip('\n').split('\t')
    for line in lines[1:]:
        f = dict(zip(head, line.rstrip('\n').split('\t')))
        i, cat, ok = f['id'], f['cat'], f['ok'] == '1'
        shown = i in after
        r = s[cat]
        r[0] += 1
        r[1] += ok
        r[2] += shown
        r[3] += ok and shown
    print('| Filter | Judged | Before | After | Right ones kept | Highlights before → after |')
    print('|---|---:|---:|---:|---:|---:|')
    for cat in sorted(s, key=lambda c: s[c][1] / s[c][0]):
        n, right, shown, both = s[cat]
        after_p = f'{100 * both / shown:.0f}%' if shown else '–'
        print(f'| {cat} | {n} | {100 * right / n:.0f}% | {after_p} | {100 * both / right:.0f}% | {cb[cat]:,} → {ca[cat]:,} |' if right else
              f'| {cat} | {n} | 0% | {after_p} | – | {cb[cat]:,} → {ca[cat]:,} |')


if __name__ == '__main__':
    main(*sys.argv[1:])
