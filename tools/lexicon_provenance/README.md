# tools/lexicon_provenance

Source traceability and licence gate for the dictionaries (Task 5C). Standard library only; nothing here writes to
`assets/*.db`. Documentation (Turkish): `docs/lexicon_provenance/`.

| File | Purpose |
|---|---|
| `registry.json` | Sources and licences, with the evidence for each value |
| `provenance.py` | Record format, lineage (`independent_count`), the `Gate` rules, JSON/CSV reports |
| `inventory.py` | Provenance records for `dict.db` and `tr_en.db`, from the build code (read-only) |
| `gate.py` | Publish gate CLI: `--mode release` (exit 1 unless all approved) or `--mode legacy` (report only) |
| `report.py` | Per-dictionary traceability numbers |
| `tatoeba_attribution.py` | Tatoeba ids, authors and licences of the example sentences (run by `lexicon-sources.yml`) |
| `apply_sources.py` | Puts the kaikki.org meanings and the Tatoeba attribution into `assets/*.db` (Hamit, 2026-12-03) |
| `apply_hand_tr.py` | Puts Hamit's hand translations (`tools/data/hand_translations.tsv.gz`) into `dict.db` syn.tr / expr.tr, keeping KeNet terms (2026-12-04) |
| `drop_unlicensed_tr.py` | Clears the two expression meanings that cannot be published (FreeDict "break through", "hard ever") (2026-12-04) |
| `apply_hand_ex.py` | Puts the hand-written English examples and definitions (`tools/data/hand_examples.tsv.gz`) into `dict.db` (2026-12-04) |
| `apply_hand_tr_en.py` | Puts the reviewed English meanings of Turkish words (`tools/data/hand_tr_en.tsv.gz`) into `tr_en.db` as hand-checked groups (2026-12-04) |
| `../data/tatoeba_en_tr.source.json` | The Tatoeba pair file (data-tatoeba release) that `dict.db` wfreq/exfreq were counted from, with its SHA-256; the counts were reproduced from it exactly (2026-12-04) |
| `compare_tr_en.py` | Compares a fresh tr_en.db (built by `.github/workflows/tr-en-sources.yml` from downloads with checksums) with the shipped one, table by table (2026-12-04) |
| `../data/tr_en.source.json` | Written by `tr-en-sources.yml`: the tr_en.db inputs with SHA-256 and which tables were rebuilt exactly; `inventory.py` gives those tables the version |
| `../data/tr_en_context.source.json` | Written by `.github/workflows/tr-en-context.yml`, which counts tr_en.db ctx/ctxn again from the current Tatoeba exports (`build_context.py --context-only`): the exports with SHA-256 and the build's `meta ctx` value; `inventory.py` gives ctx/ctxn that version while the database still holds that build (2026-12-05) |
| `../contrib/import_reports.py` | Adds the meanings learners sent with "Sözlüğe ekle ve bildir" (Google Form answers) to `dict.db` own_word as AI drafts (source `user_report`); run weekly by `.github/workflows/dictionary-reports.yml`, which opens a pull request (2026-12-07) |
| `test_sources.py` | Synthetic tests of the scripts above |
| `test_user_reports.py` | Synthetic tests of `import_reports.py` |
| `test_provenance.py` | Synthetic tests: `python3 -I -m unittest discover -s tools/lexicon_provenance -p 'test_*.py' -v` |
