#!/usr/bin/env python3
"""Takes out expression meanings that cannot be published (Hamit, 2026-12-04,
project thread "Kaynaksız sözlük kayıtlarını çeviri için hazırla").

  python3 -I tools/lexicon_provenance/drop_unlicensed_tr.py assets/dict.db

Only expr.tr of the rows below is cleared; the expression itself, its English
and its example stay. Running it again changes nothing.
"""
import sqlite3
import sys

DROP = {
    # The gate's only blocked record: FreeDict eng-tur (GPL-2.0+) cannot go into the CC BY-SA 4.0 bundle.
    ('break through', 'phrasal_verbs'): 'hamle, cepheyi yarıp geçme',
    # Unknown source, and no translation was found when it was redone (probably "hardly ever").
    ('hard ever', 'idioms'): 'Çok ama çok nadir görülen',
}


def drop(db):
    n = 0
    for (phrase, cat), tr in DROP.items():
        n += db.execute('UPDATE expr SET tr = NULL WHERE phrase = ? AND cat = ? AND tr = ?', (phrase, cat, tr)).rowcount
    return n


def main(argv=None):
    path = (argv or sys.argv[1:])[0]
    db = sqlite3.connect(path)
    n = drop(db)
    db.commit()
    if n:
        db.execute('VACUUM')
    db.close()
    print('expression meanings cleared:', n)
    return 0


if __name__ == '__main__':
    sys.exit(main())
