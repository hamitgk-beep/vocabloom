"""Synthetic tests for the licence-clean sources (apply_sources.py, tatoeba_attribution.py,
main_meanings.extract_kaikki).

  python3 -I -m unittest discover -s tools/lexicon_provenance -p 'test_*.py' -v
"""
import gzip
import json
import os
import sqlite3
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(REPO, 'tools'))
import apply_sources as A  # noqa: E402
import main_meanings as mm  # noqa: E402
import tatoeba_attribution as T  # noqa: E402
import apply_hand_tr as H  # noqa: E402
import inventory as I  # noqa: E402
import drop_unlicensed_tr as D  # noqa: E402


def write(path, rows):
    with open(path, 'w', encoding='utf-8') as f:
        f.write(''.join('\t'.join(map(str, r)) + '\n' for r in rows))


class Tatoeba(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        d = self.tmp.name
        write(f'{d}/s.tsv', [(1, 'eng', 'I like tea.', 'alice', '', ''), (2, 'tur', 'Çayı severim.', '\\N', '', ''),
                             (3, 'eng', 'I like tea.', 'carol', '', ''), (5, 'eng', 'Hi.', 'dan', '', ''),
                             (6, 'tur', 'Selam.', 'eve', '', '')])
        write(f'{d}/l.tsv', [(2, 1), (2, 3), (6, 5)])
        write(f'{d}/c.csv', [(2, 'tur', 'Çayı severim.', '')])
        self.sent = T.read_sentences([f'{d}/s.tsv'])
        self.cc0 = T.read_cc0(f'{d}/c.csv')
        self.by_text, _ = T.pair_index(self.sent, f'{d}/l.tsv', self.cc0)

    def tearDown(self):
        self.tmp.cleanup()

    def test_exact_text_only_lowest_ids_licences_and_no_invented_user(self):
        out, st = T.collect(self.sent, self.by_text, self.cc0,
                            [('w:like', 'I like tea.', 'Çayı severim.'), ('w:hi', 'Hi!', 'Selam.'),
                             ('w:own', 'Mine.', 'Benim.')],
                            [('selam', 'Selam.', 'Hi.', 6), ('selam', 'Selam.', 'Hi.', 99), ('x', 'a', 'b', None)],
                            {('Mine.', 'Benim.')})
        d = [r for r in out if r['db'] == 'dict']
        self.assertEqual(len(d), 1)  # "Hi!" is not "Hi.": no similarity matching
        self.assertEqual(d[0]['en'], [1, 'alice', 'CC-BY-2.0-FR'])  # two pairs share the text: lowest id
        self.assertEqual(d[0]['tr'], [2, None, 'CC0-1.0'])  # no owner: None, never made up
        self.assertEqual((st['dict_matched'], st['dict_unmatched'], st['dict_contrib'], st['dict_ambiguous']), (1, 1, 1, 1))
        t = [r for r in out if r['db'] == 'tr_en']
        self.assertEqual([r['en'][0] for r in t], [5])  # the stored Turkish id must match too
        self.assertEqual((st['tr_en_matched'], st['tr_en_unmatched'], st['tr_en_contrib']), (1, 1, 1))
        self.assertNotIn('Çayı', json.dumps(out, ensure_ascii=False))  # the file holds no sentence text

    def test_apply_keeps_contributions_drops_unmatched_and_is_idempotent(self):
        dpath, tpath = os.path.join(self.tmp.name, 'd.db'), os.path.join(self.tmp.name, 't.db')
        d, t = sqlite3.connect(dpath), sqlite3.connect(tpath)
        d.execute('CREATE TABLE exs(key TEXT, en TEXT, tr TEXT)')
        d.executemany('INSERT INTO exs VALUES (?,?,?)', [('w:like', 'I like tea.', 'Çayı severim.'),
                                                         ('w:hi', 'Hi!', 'Selam.'), ('w:own', 'Mine.', 'Benim.')])
        t.execute('CREATE TABLE ex(lemma TEXT, tr TEXT, en TEXT, id INTEGER)')
        t.executemany('INSERT INTO ex VALUES (?,?,?,?)', [('selam', 'Selam.', 'Hi.', 6), ('selam', 'Selam.', 'Hi.', 99),
                                                          ('benim', 'Benim.', 'Mine.', None)])
        rows, _ = T.collect(self.sent, self.by_text, self.cc0, d.execute('SELECT key, en, tr FROM exs').fetchall(),
                            t.execute('SELECT lemma, tr, en, id FROM ex').fetchall(), {('Mine.', 'Benim.')})
        st = A.attribute_examples(d, t, rows, {('Mine.', 'Benim.')})
        self.assertEqual((st['dict_attributed'], st['dict_contrib'], st['dict_dropped']), (1, 1, 1))
        self.assertEqual((st['tr_en_attributed'], st['tr_en_contrib'], st['tr_en_dropped']), (1, 1, 1))
        self.assertEqual(d.execute('SELECT en, en_id, tr_id, en_user, tr_user, en_lic, tr_lic FROM exs ORDER BY en').fetchall(),
                         [('I like tea.', 1, 2, 'alice', None, 'CC-BY-2.0-FR', 'CC0-1.0'), ('Mine.', None, None, None, None, None, None)])
        self.assertEqual(t.execute('SELECT lemma, id, en_id, en_user, tr_user FROM ex ORDER BY lemma').fetchall(),
                         [('benim', None, None, None, None), ('selam', 6, 5, 'dan', 'eve')])
        again = A.attribute_examples(d, t, rows, {('Mine.', 'Benim.')})
        self.assertEqual((again['dict_dropped'], again['tr_en_dropped']), (0, 0))


class Meanings(unittest.TestCase):
    def test_extract_kaikki_groups_turkish_by_sense(self):
        lines = [json.dumps({'word': 'Blond', 'lang_code': 'en', 'pos': 'adj', 'senses': [
            {'glosses': ['pale'], 'translations': [{'lang_code': 'tr', 'word': 'sarışın'}, {'code': 'de', 'word': 'blond'}]}],
            'translations': [{'code': 'tr', 'word': 'altın sarısı', 'sense': 'golden'}, {'code': 'tr', 'word': 'sarı', 'sense': 'golden'}]}),
            json.dumps({'word': 'Blond', 'lang_code': 'de', 'senses': []}), 'not json']
        with tempfile.TemporaryDirectory() as tmp:
            out = os.path.join(tmp, 'm.jsonl.gz')
            mm.extract_kaikki(lines, out)
            with gzip.open(out, 'rt', encoding='utf-8') as f:
                self.assertEqual([json.loads(x) for x in f], [{'w': 'blond', 'wk': ['sarışın', 'altın sarısı, sarı']}])

    def test_order_like_keeps_old_line_positions(self):
        self.assertEqual(mm.order_like('blond', ['sarışın', 'altın sarısı, sarı', 'yeni'], ['altın sarısı, sarı', 'sarışın']),
                         ['altın sarısı, sarı', 'sarışın', 'yeni'])

    def test_rebuild_ft_uses_only_the_new_input(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = sqlite3.connect(os.path.join(tmp, 'd.db'))
            db.executescript('CREATE TABLE ft(word TEXT PRIMARY KEY, tr TEXT); CREATE TABLE sense(lemma TEXT, pos TEXT, rank INTEGER, syn_id INTEGER);'
                             'CREATE TABLE exc(form TEXT, lemma TEXT, pos TEXT);')
            db.executemany('INSERT INTO ft VALUES (?,?)', [('house', '["ev", "hane"]'), ('gone', '["eski"]')])
            db.executemany('INSERT INTO sense VALUES (?,?,?,?)', [('house', 'n', 0, 1), ('book', 'n', 0, 2)])
            st, lost, added = A.rebuild_ft(db, [{'w': 'house', 'wk': ['hane, hanedan', 'ev']}, {'w': 'books', 'wk': ['kitaplar']},
                                                {'w': 'new', 'wk': ['yeni']}])
            ft = {w: json.loads(t) for w, t in db.execute('SELECT word, tr FROM ft')}
            self.assertEqual(ft, {'house': ['ev', 'hane, hanedan'], 'new': ['yeni']})  # old order kept, "books" is a form
            self.assertEqual((lost, added), (['gone'], ['new']))


class HandTranslations(unittest.TestCase):
    def db(self):
        db = sqlite3.connect(':memory:')
        db.executescript('CREATE TABLE syn(id INTEGER PRIMARY KEY, pos TEXT, gloss TEXT, examples TEXT, words TEXT, tr TEXT);'
                         'CREATE TABLE expr(id INTEGER PRIMARY KEY, phrase TEXT, cat TEXT, tr TEXT);')
        db.executemany('INSERT INTO syn VALUES (?,?,?,?,?,?)', [
            (1, 'n', 'a human being', '[]', '["person", "individual"]', '["birey", "fert", "uydurma"]'),
            (2, 'n', 'x', '[]', '["comb"]', '["tarak"]')])
        db.executemany('INSERT INTO expr VALUES (?,?,?,?)', [
            (10, 'for a song', 'idioms', 'şarkı için'), (11, 'pull back', 'phrasal_verbs', 'çekilmek'),
            (12, 'hard ever', 'idioms', 'eski')])
        return db

    HAND = {'S1': {'id': 'S1', 'en': 'person, individual', 'tr': 'kişi, insan; birey'},
            'E10': {'id': 'E10', 'en': 'for a song', 'tr': 'çok ucuza, yok pahasına'},
            'E11': {'id': 'E11', 'en': 'pull back', 'tr': 'geri çekilmek'},
            'E12': {'id': 'E12', 'en': 'hard ever', 'tr': ''}}

    def test_keeps_kenet_drops_ai_keeps_known_expr_and_is_idempotent(self):
        db = self.db()
        st = H.apply(db, self.HAND, {1: {'birey', 'fert'}}, keep_expr={11})
        self.assertEqual(json.loads(db.execute('SELECT tr FROM syn WHERE id=1').fetchone()[0]), ['fert', 'kişi', 'insan', 'birey'])
        self.assertEqual(json.loads(db.execute('SELECT tr FROM syn WHERE id=2').fetchone()[0]), ['tarak'])
        tr = dict(db.execute('SELECT id, tr FROM expr'))
        self.assertEqual(tr, {10: 'çok ucuza, yok pahasına', 11: 'çekilmek', 12: 'eski'})
        self.assertEqual((st['syn_ai_terms_dropped'], st['expr_known_source_kept'], st['empty_skipped']), (1, 1, 1))
        again = H.apply(db, self.HAND, {1: {'birey', 'fert'}}, keep_expr={11})
        self.assertEqual((again['syn_rows_changed'], again['expr_rows_changed']), (0, 0))

    def test_storilex_sheet_values_are_protected(self):
        # "affect" is listed in the contributor sheet more than once; every listing counts.
        v = H.storilex_values()
        self.assertIn(('affect', 'etkilemek (≠ effect: etki, sonuç)'), v)
        self.assertIn(('lorry', 'kamyon (UK; US: truck)'), v)

    def test_drop_clears_only_the_listed_meanings(self):
        db = sqlite3.connect(':memory:')
        db.execute('CREATE TABLE expr(id INTEGER PRIMARY KEY, phrase TEXT, cat TEXT, tr TEXT)')
        db.executemany('INSERT INTO expr VALUES (?,?,?,?)', [(1, 'break through', 'phrasal_verbs', 'hamle, cepheyi yarıp geçme'),
                                                            (2, 'break through', 'idioms', 'hamle, cepheyi yarıp geçme'),
                                                            (3, 'hard ever', 'idioms', 'başka')])
        self.assertEqual(D.drop(db), 1)
        self.assertEqual([r[0] for r in db.execute('SELECT tr FROM expr ORDER BY id')], [None, 'hamle, cepheyi yarıp geçme', 'başka'])
        self.assertEqual(D.drop(db), 0)

    def test_stops_when_english_changed(self):
        db = self.db()
        with self.assertRaises(SystemExit):
            H.apply(db, {'S2': {'id': 'S2', 'en': 'brush', 'tr': 'fırça'}}, {}, set())

    def test_inventory_names_the_hand_source(self):
        db = self.db()
        H.apply(db, self.HAND, {1: {'birey', 'fert'}}, keep_expr={11})
        st = {}
        recs = list(I.syn_records(db, None, st, {1: {'kişi', 'insan', 'birey'}}))
        tr = [r for r in recs if r['field'] == 'tr']
        self.assertEqual([(r['sources'][0]['id'], r['count']) for r in tr],
                         [('storilex_hand_translation', 3), ('unknown', 1), ('unknown', 1)])
        self.assertEqual(len({r['id'] for r in recs}), len(recs))
        self.assertTrue(tr[0]['human_verified'])


if __name__ == '__main__':
    unittest.main()
