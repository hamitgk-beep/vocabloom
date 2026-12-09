"""Synthetic tests of tools/contrib/import_reports.py ("Sözlüğe ekle ve bildir").

  python3 -I -m unittest discover -s tools/lexicon_provenance -p 'test_*.py' -v
"""
import json
import os
import sqlite3
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(REPO, 'tools', 'contrib'))
import import_reports as R  # noqa: E402
import inventory as I  # noqa: E402

CSV = '''Timestamp,Kelime,Türkçe,İngilizce tanım,Kaynak,Sürüm
07/12/2026 11:20:00,storilex-deneme,deneme,test,test,dev
07/12/2026 11:21:00,landforms,yer şekilleri,,ai:openai:gpt-4o-mini,1.4.0
07/12/2026 11:22:00,landforms,yeryüzü şekilleri,,ai:gemini:flash,1.4.0
07/12/2026 11:23:00,landforms,yeryüzü şekilleri,,ai:anthropic:haiku,1.4.0
07/12/2026 11:24:00,bank,banka,,ai:openai:gpt-4o-mini,1.4.0
07/12/2026 11:25:00,gap word,boşluk sözü,a word with no Turkish yet,ai:mistral:small,1.4.0
07/12/2026 11:25:30,local word,yerel söz,,ai:ollama:llama3,1.4.0
07/12/2026 11:26:00,spam,http://example.com,,ai:openai:x,1.4.0
07/12/2026 11:27:00,Robert;DROP,isim,,ai:openai:x,1.4.0
07/12/2026 11:28:00,nooky,sikiş,,ai:openai:x,1.4.0
09/12/2026 10:00:00,naughty,müstehcen,"But Peter, who was very naughty, ran.",wrong_meaning:wn:2:likely:7:26,1.5.0
'''


def db():
    d = sqlite3.connect(':memory:')
    d.executescript('''
      CREATE TABLE syn(id INTEGER PRIMARY KEY, words TEXT, tr TEXT);
      CREATE TABLE sense(lemma TEXT, syn_id INTEGER);
      CREATE TABLE ft(word TEXT, tr TEXT);
      CREATE TABLE own_word(word TEXT PRIMARY KEY, senses TEXT NOT NULL, keep_tr TEXT NOT NULL DEFAULT '[]',
        status TEXT NOT NULL, reviewed INTEGER NOT NULL DEFAULT 0, action TEXT, source TEXT, note TEXT);
      CREATE TABLE own_expr(phrase TEXT, cat TEXT, senses TEXT NOT NULL, status TEXT NOT NULL,
        reviewed INTEGER NOT NULL DEFAULT 0, source TEXT);
    ''')
    d.executemany('INSERT INTO syn VALUES (?,?,?)', [(1, '["bank"]', '["banka"]'), (2, '["gap word"]', None)])
    d.executemany('INSERT INTO sense VALUES (?,?)', [('bank', 1), ('gap word', 2)])
    return d


class UserReports(unittest.TestCase):
    def test_checks_and_adds_drafts_once(self):
        d = db()
        st, added = R.apply(d, R.read_reports(CSV))
        self.assertEqual(added, ['gap word', 'landforms'])
        self.assertEqual((st['skipped_test'], st['skipped_has_turkish'], st['skipped_bad_turkish'], st['skipped_bad_word'],
                          st['skipped_vulgar'], st['skipped_provider_not_listed'], st['skipped_wrong_meaning']), (1, 1, 1, 1, 1, 1, 1))
        row = d.execute("SELECT senses, status, reviewed, source FROM own_word WHERE word='landforms'").fetchone()
        s = json.loads(row[0])
        # The Turkish reported most often wins.
        self.assertEqual((s[0]['tr'], s[0]['src'], s[0]['via']), ('yeryüzü şekilleri', 'user_report', 'ai:gemini:flash'))
        self.assertEqual(row[1:], ('ai_draft_unreviewed', 0, 'user_report'))
        gap = json.loads(d.execute("SELECT senses FROM own_word WHERE word='gap word'").fetchone()[0])
        self.assertEqual(gap[0]['en'], 'a word with no Turkish yet')
        # Again with the same answers: nothing new (the words have Turkish now).
        again, added2 = R.apply(d, R.read_reports(CSV))
        self.assertEqual(added2, [])
        self.assertEqual(d.execute('SELECT COUNT(*) FROM own_word').fetchone()[0], 2)

    def test_inventory_names_the_report_source(self):
        d = db()
        R.apply(d, R.read_reports(CSV))
        recs = list(I.own_records(d, {}))
        self.assertEqual({r['sources'][0]['id'] for r in recs}, {'storilex_user_report'})
        self.assertTrue(all(r['ai'] == 'generated' and r['human_verified'] is False for r in recs))


if __name__ == '__main__':
    unittest.main()
