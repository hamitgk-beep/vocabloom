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
import apply_hand_ex as X  # noqa: E402
import apply_hand_tr_en as Y  # noqa: E402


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

    def test_standard_names_with_a_vulgar_word_are_kept(self):
        # "bok böceği" is the dung beetle (WordNet "tumblebug"); a slur is still left out.
        db = sqlite3.connect(':memory:')
        db.executescript('CREATE TABLE syn(id INTEGER PRIMARY KEY, words TEXT, tr TEXT);'
                         'CREATE TABLE sense(lemma TEXT, syn_id INTEGER);'
                         'CREATE TABLE expr(id INTEGER PRIMARY KEY, phrase TEXT, cat TEXT, tr TEXT);')
        db.executemany('INSERT INTO syn VALUES (?,?,?)', [(1, '["tumblebug"]', None), (2, '["nooky"]', None)])
        db.executemany('INSERT INTO sense VALUES (?,?)', [('tumblebug', 1), ('nooky', 2)])
        H.apply(db, {'S1': {'id': 'S1', 'en': 'tumblebug', 'tr': 'bok böceği'},
                     'S2': {'id': 'S2', 'en': 'nooky', 'tr': 'cinsel ilişki, sikiş'}}, {}, set())
        self.assertEqual(json.loads(db.execute('SELECT tr FROM syn WHERE id=1').fetchone()[0]), ['bok böceği'])
        self.assertEqual(json.loads(db.execute('SELECT tr FROM syn WHERE id=2').fetchone()[0]), ['cinsel ilişki'])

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


class HandExamples(unittest.TestCase):
    def db(self):
        db = sqlite3.connect(':memory:')
        db.execute('CREATE TABLE expr(id INTEGER PRIMARY KEY, phrase TEXT, cat TEXT, tr TEXT, en TEXT, forms TEXT, '
                   'ex TEXT, entr TEXT, extr TEXT)')
        db.executemany('INSERT INTO expr VALUES (?,?,?,?,?,?,?,?,?)', [
            (1, 'zz cave in', 'phrasal_verbs', 'çökmek', 'collapse', None, 'Old roof caved in.', None, None),
            (2, 'zz stride', 'phrasal_verbs', 'uzun adım', 'old def', None, None, None, None),
            (3, 'zz with ages', 'idioms', 'uzun zaman', 'x', None, 'Old ex.', None, 'Eski.'),
            (4, 'zz left alone', 'idioms', 'y', 'z', None, 'Untouched.', None, None)])
        return db

    def row(self, hid, phrase, want, en='', ex='', extr='', kaynak='bilgi'):
        return {'id': hid, 'ifade': phrase, 'istenen': want, 'en': en, 'ex': ex, 'extr': extr, 'kaynak': kaynak}

    def hand(self):
        return {'E1': self.row('E1', 'zz cave in', 'ornek', ex='The tunnel caved in.', extr='Tünel çöktü.'),
                'E2': self.row('E2', 'zz stride', 'aciklama', en='to walk with long steps', ex='He strode in.', extr='Uzun adımlarla girdi.'),
                'E3': self.row('E3', 'zz with ages', 'ornek', kaynak='BULUNAMADI')}

    def test_applies_example_definition_and_removal_idempotently(self):
        db = self.db()
        st = X.apply(db, self.hand())
        rows = {r[0]: r[1:] for r in db.execute('SELECT id, en, ex, extr FROM expr')}
        self.assertEqual(rows[1], ('collapse', 'The tunnel caved in.', 'Tünel çöktü.'))
        self.assertEqual(rows[2], ('to walk with long steps', 'He strode in.', 'Uzun adımlarla girdi.'))
        self.assertEqual(rows[3], ('x', None, None))
        self.assertEqual(rows[4], ('z', 'Untouched.', None))
        self.assertEqual((st['changed'], st['removed'], st['en']), (2, 1, 1))
        self.assertEqual(X.apply(db, self.hand()), {'unchanged': 3})

    def test_definition_row_keeps_an_existing_example(self):
        db = self.db()
        X.apply(db, {'E4': self.row('E4', 'zz left alone', 'aciklama', en='new def', ex='New ex.', extr='Yeni.')})
        self.assertEqual(db.execute('SELECT en, ex FROM expr WHERE id=4').fetchone(), ('new def', 'Untouched.'))

    def test_stops_when_phrase_changed(self):
        with self.assertRaises(SystemExit):
            X.apply(self.db(), {'E1': self.row('E1', 'zz give in', 'ornek', ex='a')})

    def test_inventory_names_the_hand_example_source(self):
        db = self.db()
        X.apply(db, self.hand())
        idx = {int(k[1:]): {'en': r['en'], 'ex': r['ex']} for k, r in self.hand().items()}
        recs = [r for r in I.expr_records(db, REPO, None, {}, {}, idx) if r['field'] in ('en', 'ex')]
        got = {(r['key'], r['field']): r['sources'][0]['id'] for r in recs}
        self.assertEqual(got[('zz cave in|phrasal_verbs', 'ex')], 'storilex_hand_examples')
        self.assertEqual(got[('zz stride|phrasal_verbs', 'en')], 'storilex_hand_examples')
        self.assertEqual(got[('zz stride|phrasal_verbs', 'ex')], 'storilex_hand_examples')
        self.assertEqual(got[('zz cave in|phrasal_verbs', 'en')], 'unknown')
        self.assertEqual(got[('zz left alone|idioms', 'ex')], 'unknown')
        self.assertNotIn(('zz with ages|idioms', 'ex'), got)
        self.assertTrue(all(r.get('human_verified') for r in recs if r['sources'][0]['id'] == 'storilex_hand_examples'))

    def test_shipped_file_matches_the_export(self):
        hand = X.read_hand_ex()
        self.assertEqual(len(hand), 10022)
        self.assertTrue(all(r['ex'] or X.not_found(r) for r in hand.values()))
        self.assertTrue(all(r['en'] for r in hand.values() if 'aciklama' in r['istenen']))


class TatoebaCounts(unittest.TestCase):
    def test_counts_name_the_reproduced_pair_file(self):
        db = sqlite3.connect(':memory:')
        for t in ('sense', 'exc', 'fam', 'famg', 'wfreq', 'exfreq', 'exd'):
            db.execute(f'CREATE TABLE {t}(phrase TEXT, cat TEXT)')
        db.execute("INSERT INTO wfreq VALUES ('a', 'b')")
        recs = {r['table']: r for r in I.table_records(db, {}, REPO)}
        s = recs['wfreq']['sources'][0]
        self.assertEqual(s['id'], 'tatoeba_stats')
        self.assertIn('sha256 9e978d08837e', s['version'])
        self.assertEqual(recs['exfreq']['sources'][0]['id'], 'tatoeba_stats')
        self.assertEqual(recs['sense']['sources'][0]['id'], 'princeton_wordnet')
        # Without the source file the counts stay under the undated Tatoeba source.
        self.assertEqual({r['table']: r for r in I.table_records(db, {})}['wfreq']['sources'][0]['id'], 'tatoeba')


class TrEnVersions(unittest.TestCase):
    def test_versions_only_for_tables_rebuilt_exactly(self):
        v = I.tr_en_versions(REPO)
        j = json.load(open(os.path.join(REPO, I.TR_EN_SOURCE_FILE), encoding='utf-8'))
        self.assertEqual('senses' in v, j['compare']['lemma_senses_wiktionary']['equal'])
        self.assertEqual('rank' in v, j['compare']['lemma_rank_wiktionary']['equal'])
        self.assertIn(j['files']['tr.jsonl']['sha256'][:12], v.get('senses', j['files']['tr.jsonl']['sha256'][:12]))
        self.assertEqual(I.tr_en_versions(None), {})

    def test_rank_and_form_are_split(self):
        t = sqlite3.connect(':memory:')
        t.executescript('CREATE TABLE lemma(word TEXT, rank INTEGER, senses TEXT); CREATE TABLE form(form TEXT, lemma TEXT);'
                        'CREATE TABLE ex(lemma TEXT, tr TEXT, en TEXT, id INTEGER); CREATE TABLE ctx(lemma TEXT);'
                        'CREATE TABLE ctxn(lemma TEXT); CREATE TABLE meta(key TEXT, value TEXT);')
        t.executemany('INSERT INTO lemma VALUES (?,?,?)', [('ev', 1, '[{"p": "noun", "g": ["house"]}]'),
                                                            ('yeni', 2, '[{"s": "st", "g": ["new"]}]')])
        t.executemany('INSERT INTO form VALUES (?,?)', [('evler', 'ev'), ('evi', 'ev'), ('yeni', 'yeni')])
        d = sqlite3.connect(':memory:')
        d.executescript('CREATE TABLE ft(word TEXT, tr TEXT); CREATE TABLE syn(id INTEGER, gloss TEXT, words TEXT, tr TEXT);'
                        'CREATE TABLE meta(key TEXT, value TEXT);')
        recs = [r for r in I.tr_en_records(t, d, {}, None, {}, REPO) if r['table'] in ('lemma', 'form') and r['key'] in ('*', 'wiktionary')]
        got = {(r['table'], r['key']): (r['count'], bool(r['sources'][0].get('version'))) for r in recs}
        if I.tr_en_versions(REPO).get('form'):
            self.assertEqual(got[('lemma', 'wiktionary')], (1, True))
            self.assertEqual(got[('lemma', '*')], (1, False))
            self.assertEqual(got[('form', 'wiktionary')], (2, True))
            self.assertEqual(got[('form', '*')], (1, False))


class HandTrEn(unittest.TestCase):
    def db(self):
        t = sqlite3.connect(':memory:')
        t.execute('CREATE TABLE lemma(word TEXT, rank INTEGER, senses TEXT)')
        t.execute('INSERT INTO lemma VALUES (?,?,?)', ('ait olmak', 1, json.dumps(
            [{'p': 'verb', 'g': ['house'], 's': None}, {'p': 'verb', 'g': ['belong to (x)', 'belong (y)'], 's': 'wn'}])))
        return t

    ROW = {'turkce': 'ait olmak', 'sense': '1.1', 'wordnet': 'belong (y)', 'yeni_ingilizce': 'belong, appertain'}

    def test_splits_keeps_flat_order_and_is_idempotent(self):
        t = self.db()
        self.assertEqual(Y.apply(t, [self.ROW])['glosses_replaced'], 1)
        s = json.loads(t.execute('SELECT senses FROM lemma').fetchone()[0])
        self.assertEqual([g for x in s for g in x['g']], ['house', 'belong to (x)', 'belong, appertain'])
        self.assertEqual([x.get('s') for x in s], [None, 'wn', 'st'])
        self.assertEqual(Y.apply(t, [self.ROW]), {'unchanged': 1, 'words_changed': 0})

    def test_stops_when_gloss_changed(self):
        with self.assertRaises(SystemExit):
            Y.apply(self.db(), [{**self.ROW, 'wordnet': 'something else'}])

    def test_shipped_file(self):
        rows = Y.read_hand_tr_en()
        self.assertEqual(len(rows), 360)
        self.assertTrue(all(r['yeni_ingilizce'] for r in rows))


if __name__ == '__main__':
    unittest.main()


class TrEnContext(unittest.TestCase):
    def test_version_only_while_the_database_holds_that_build(self):
        with tempfile.TemporaryDirectory() as repo:
            os.makedirs(os.path.join(repo, 'tools', 'data'))
            with open(os.path.join(repo, I.TR_EN_CONTEXT_FILE), 'w', encoding='utf-8') as f:
                json.dump({'built': '2026-12-05', 'meta_ctx': '10 Tatoeba sentences, 3 context rows',
                           'files': {'tur.tsv.bz2': {'sha256': 'ab' * 32, 'last_modified': 'Sat, 05 Dec 2026 06:38:54 GMT'}}}, f)
            t = sqlite3.connect(':memory:')
            t.execute('CREATE TABLE meta(key TEXT, value TEXT)')
            t.execute("INSERT INTO meta VALUES ('ctx', '10 Tatoeba sentences, 3 context rows')")
            v = I.tr_en_context_version(t, repo)
            self.assertIn('abababababab', v)
            self.assertIn('05 Dec 2026', v)
            t.execute("UPDATE meta SET value='11 Tatoeba sentences, 3 context rows'")
            self.assertIsNone(I.tr_en_context_version(t, repo))
            self.assertIsNone(I.tr_en_context_version(t, None))
