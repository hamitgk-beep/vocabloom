# Reader filter audit (December 2026)

Hamit reported that the reader's **Idioms** filter underlined many ordinary phrases in *The Adventures of Reddy
Fox* ("I wish", "too late", "good run", "taking a nap", "closed his eyes", "shut his mouth", "had done with",
"Oh, my") and that some underlines seemed to take a word from the next sentence. This audit checks **every
reader filter** (13 expression filters, 4 word-type filters, 14 grammar filters) on library books, measures how
often each one is right, fixes the commonest causes and measures again.

## Method

1. `dump_filters_test.dart` opens `assets/dict.db` read-only and reads books exactly as the reader does
   (`importLibraryMarkdown`, `analyze`, `ParaAnalysis.expressionsAt` for expressions, `ParaAnalysis.grammar` for
   grammar). It writes every highlight with its sentence, the places of the words, whether it spans two
   sentences and the punctuation between its words.
2. **12 development books** (A2 to B2): Reddy Fox, Johnny Chuck, Uncle Wiggily's Adventures, The Wonderful
   Wizard of Oz, Pinocchio, Alice in Wonderland, A Christmas Carol, Black Beauty, Treasure Island, The Secret
   Garden, Tom Sawyer, The Call of the Wild: **209,371 highlights**.
3. `sample.py` draws a fixed-seed sample per filter (838 highlights, 80 for idioms); each was judged by hand
   (`labels.tsv`, 1 = right). The idiom test: is it used here with its fixed, figurative meaning? A phrasal verb
   or prepositional phrase counts when it is a fixed combination; word-type filters count when the word is that word.
4. Fixes, then the same books are read again. `score.py` reports, per filter, the precision before, the precision
   of the sampled highlights still shown after, and how many of the right ones were kept.
5. **Held-out check** on 3 books the rules were not made on (Peter Pan, Heidi, The Jungle Book): 253 new highlights
   of the weakest filters judged before any of them was looked at for fixes (`holdout_sample.tsv`).

## Results on the 12 development books

| Filter | Judged | Before | After | Right ones kept | Highlights before → after |
|---|---:|---:|---:|---:|---:|
| informal_slang | 24 | 8% | 100% | 100% | 24 → 2 |
| idioms | 80 | 39% | 97% | 90% | 3,576 → 1,156 |
| prepositional_phrases | 40 | 52% | 91% | 100% | 6,312 → 4,354 |
| chunks | 25 | 56% | 88% | 100% | 1,384 → 1,032 |
| discourse_markers | 40 | 60% | 92% | 96% | 5,480 → 3,016 |
| phrasal_verbs | 40 | 72% | 78% | 100% | 6,550 → 6,328 |
| polite_phrases | 25 | 76% | 95% | 100% | 93 → 68 |
| conjunctions | 40 | 88% | 100% | 100% | 44,660 → 42,357 |
| g_causative | 25 | 88% | 88% | 100% | 211 → 210 |
| g_passive | 25 | 88% | 92% | 100% | 2,229 → 2,096 |
| g_relative | 25 | 88% | 92% | 100% | 2,311 → 2,256 |
| irregular_verbs | 30 | 93% | 100% | 100% | 51,514 → 50,035 |
| collocations | 25 | 96% | 100% | 100% | 578 → 524 |
| dependent_prepositions | 25 | 96% | 100% | 100% | 931 → 907 |
| g_comparison | 25 | 96% | 100% | 100% | 2,207 → 2,180 |
| g_conditionals | 25 | 96% | 96% | 96% | 445 → 484 |
| g_reported | 25 | 96% | 96% | 100% | 469 → 472 |
| g_used_to | 25 | 96% | 96% | 100% | 132 → 132 |
| binomials | 25 | 100% | 100% | 100% | 432 → 420 |
| confusables | 15 | 100% | 100% | 100% | 10,961 → 10,890 |
| false_friends | 15 | 100% | 100% | 93% | 702 → 606 |
| g_emphasis | 25 | 100% | 100% | 100% | 31 → 34 |
| g_gerund_inf | 25 | 100% | 100% | 100% | 3,069 → 3,025 |
| g_participles | 25 | 100% | 100% | 100% | 961 → 944 |
| g_past_modals | 25 | 100% | 100% | 100% | 576 → 576 |
| g_tags | 25 | 100% | 100% | 100% | 76 → 91 |
| g_tenses | 25 | 100% | 100% | 100% | 55,492 → 55,641 |
| modal_verbs | 25 | 100% | 100% | 100% | 7,831 → 7,750 |
| proverbs | 8 | 100% | 100% | 88% | 8 → 7 |
| similes | 15 | 100% | 100% | 100% | 15 → 15 |
| uk_us | 15 | 100% | 100% | 100% | 111 → 111 |

## Results on the 3 held-out books

| Filter | Judged | Before | After | Right ones kept | Highlights before → after |
|---|---:|---:|---:|---:|---:|
| informal_slang | 8 | 0% | 0% | – | 8 → 1 |
| idioms | 70 | 39% | 79% | 100% | 1,067 → 441 |
| discourse_markers | 35 | 40% | 93% | 93% | 1,724 → 842 |
| prepositional_phrases | 35 | 63% | 88% | 100% | 2,502 → 1,784 |
| chunks | 25 | 64% | 100% | 94% | 411 → 306 |
| polite_phrases | 15 | 67% | 91% | 100% | 23 → 17 |
| phrasal_verbs | 35 | 89% | 89% | 100% | 2,595 → 2,514 |
| conjunctions | 30 | 90% | 93% | 100% | 15,979 → 15,102 |

The development numbers are optimistic for idioms, because the idiom list below was chosen while looking at
these books; the held-out books are the honest estimate: **idioms 39 % → 79 %, discourse markers 40 % → 93 %,
prepositional phrases 63 % → 88 %, chunks 64 % → 100 %, polite phrases 67 % → 91 %**, with every right idiom kept.
In Reddy Fox the idiom underlines went from 93 to 32.

## What was wrong and what changed

| Cause | Example | Fix |
|---|---|---|
| Ordinary phrases in the idiom list (the dictionary's idioms come partly from Wiktionary) | "I wish", "too late", "long time", "other side", "good run", "take a nap" | `hiddenIdioms` in `lib/nlp/reader_filters.dart`: ~330 entries judged by hand from the 788 idioms found in the books; the dictionary itself is unchanged |
| Body and household actions read as idioms | "closed his eyes", "shut his mouth", "open the door" | in the same list; "open one's mouth" only after a negation ("would not open his mouth") |
| Expression across a comma, quote or semicolon | "Oh, my", "look, for instance", "feel, for he", "serve you, ma'am; I am right" | `_oneClause`: no punctuation between neighbouring words, no full stop / quote / colon in a gap |
| Grammar across a closing quote | "'Who are YOU?' said" read as passive "are said"; "'So she had,' cried" as past perfect | `grammar_marks.dart`: a sentence is read in parts at a closing quote and at ; : |
| The matcher took a word for another | "only" and "ones" as "on" ("had only" = "have on"), "better" as "bet" ("you better" = "you bet"), "best" as "well", "lately" as "late" | `PhraseMatcher`: prepositions, particles and pronouns match only themselves; no -er / -est / -ly forms |
| Any determiner stood for the article | "ring the bell" as "ring a bell", "at that moment" as "at the moment", "had no word" as "have a word" | `_articlesFit`: a / an with a / an, the with the; a possessive for a / an; free only in collocations |
| Names and titles | "said Uncle Wiggily" as "say uncle", "the White Rabbit", "Chuck off" | a capital word inside the expression (not in headings) |
| Discourse markers in ordinary use | "very well", "still closed", "right in the middle", "a sort of fairy" | "well", "right", "still", "so", "now" … only between punctuation; "you know", "you see" next to punctuation; "sort of" not after a determiner |
| Adverbs and prepositions as conjunctions | "so big", "after giving", "the day before", "once or twice", "not yet" | context rules for so / before / after / till / until / since / once / yet |
| Slang and polite phrases in their literal sense | "tongues hanging out", "I'm in a hurry", "I'm afraid of him", "not at all crushed" | "hang out" only with "with" / "together"; "I'm in", "Not at all." only on their own; "I'm afraid" not before of / to / for |
| Literal prepositional phrases | "in this", "to it", "on the floor", "in the house", "in all this country" | preposition + pronoun hidden; ~60 place phrases hidden; "in all" only at a clause end |
| Grammar details | "went on, turning" as preposition + gerund; "had better" as comparative; "so smart that he could" as relative clause; "If they are timid it makes them shy" (no comma) | fixed in `grammar_marks.dart` |
| Irregular verb forms that are nouns | "the left", "a bit", "you may lay to it" | not after a determiner, "little", or (for lay, found, saw …) after "to" / a modal |

**Sentence boundary.** In the current code no highlight takes words from two sentences (0 of 209,371): the
matcher already stops at a full stop. What looked like it were highlights across a comma or a closing quote
("Oh, my", "it was!" said → passive "was said"): 360 such highlights across `. ; : ! ? "` before, 1 after
(an abbreviation, "Mrs."), and none across a comma among the expression filters.

## What is not fixed

- **Phrasal verbs (78–89 %)**: the rest are literal verb + preposition ("slept in the bed", "came through the
  door", "sped up the mountain"). That needs the sentence's structure; the literal check of Task 5H catches some.
- **Informal & slang**: only 8 entries occur in children's books and nearly all are literal ("hanging out the
  washing", "bucks" = male deer). After the fixes 1–2 highlights remain in 15 books.
- The idiom list covers the idioms of these 15 books; idioms not seen here are judged only by the general rules
  (names, articles, punctuation). Running this audit on new books and adding to `hiddenIdioms` is cheap.
- Some idioms are right in one sentence and literal in another ("over his head", "up in the air", "all along");
  the list hides the ones that were literal far more often; "all along" and "open one's mouth" have context rules.
- Desktop hover bubbles read the matches without these rules; the underline, the tap and the panel use them.

## Second round (phrasal verbs, idioms, slang)

After the first round the weakest filters were phrasal verbs, idioms on unseen books and slang. The second round
looked at what the first-round rules still showed, wrote rules for the commonest wrong kinds, and measured on
**three more books that neither round was built on**: A Little Princess (pg-146), The Wind in the Willows
(pg-289) and Through the Looking-Glass (pg-12). Their judged sample is `fresh_sample.tsv` (60 idioms, 60 phrasal
verbs, the one slang highlight), drawn from the first-round output.

| Filter | Books | After round 1 | After round 2 | Right ones kept | Highlights |
|---|---|---:|---:|---:|---:|
| Phrasal verbs | 3 new books | 80% | 96%* | 100% | 1,885 → 1,735 |
| Phrasal verbs | 12 development books | 78% | 88% | 100% | 6,318 → 5,992 |
| Phrasal verbs | 3 held-out books | 89% | 97% | 97% | 2,473 → 2,318 |
| Idioms | 3 new books | 88% | 88% | 100% | 387 → 377 |
| Idioms | 3 held-out books | 79% | 93%* | 100% | 441 → 387 |
| Informal & slang | 18 books | 1 wrong left | 0 wrong left | – | 4 → 3 |

\* Not independent: the held-out books were looked at to find the idiom words, and four phrasal-verb rules
("stand by the table", "stood for a long time", "lived in a castle", "lay in bed") were added after the new books
had been judged. Before those four rules the new books measured **89%** for phrasal verbs; that is the honest
figure for unseen books. For idioms the honest figure is **88%** (new books, no change in round 2).

What changed (`lib/nlp/reader_filters.dart`):
- Phrasal verbs: a verb of moving or resting (sit, stand, lie, go, come, run, walk, live, …) with in / on /
  through / up / down / at / onto / along and then a determiner is a place, not the phrasal verb ("sat on the
  bench", "came through the door", "ran down the steps"). Left alone: "sit up a little", "went on the Badger"
  (went on speaking), "go through the papers", "stand by each other", and transitive verbs ("rolled up his sleeves").
- Phrasal verbs: after a determiner or a name's "'s" the first word is a noun ("Thornton's hand in his teeth").
- Phrasal verbs ending in "for" before a length of time are hidden ("stood for a long time").
- Idioms: about 30 adjective + noun entries that are literal in stories ("big guns", "black hats", "deep water");
  "give someone a hand" only with "a" (not "gave her his hand"); "just the same" not after be / look / seem;
  "all along" not before a preposition; "can't stand up"; "all set free".
- Slang: "bucks" / "buck" only after a number or "a few" (money, not deer).
- "hot air" stays: the 5I literal-reading card handles it (test/sentence_analyzer_5m_test.dart).

What the second round hid that was right: in the 30 sampled hidden highlights of each set, "his strength lay in
his hug" (lie in) and "fell on the trail" (come upon). The new books' remaining idiom errors are all different
words ("keep your head under the leaves", "saw the light" = a lamp), so a list cannot cover them; that needs the
sentence's meaning.

## Third step: a preposition that opens its own phrase

Hamit found "I've fallen by this time" (Alice, chapter I) marked as the phrasal verb "fall by" (visit). The
particle "by" belongs to "by this time". Before a two-word phrasal verb whose particle is also a preposition is
shown, the reader now checks whether that preposition opens a phrase of its own:
- another dictionary expression starts there (a prepositional phrase, discourse marker or chunk: "on board",
  "in front of", "in spite of", "by chance", "on end"), unless the next word is an owner or a pronoun that is
  also the verb's object ("drinking in his words", "tried it on her own head"); or
- a time follows after by / in / on / till / until / since / before / during / within ("by this time",
  "in the morning", "on that day", "by now").
"over", "up", "out", "off", "down", "away" and "back" are left out ("hand it over here", "ran out of breath").

This hides 123 phrasal-verb highlights in the 12 development books, 57 in the held-out books and 38 in the new
books. A check of 50 hidden highlights from a first draft found 5 right ones; "hand it over here", "thought it
over and over" and "gone through that day" led to leaving out "over" and the time check after "through". The two
left are "joining in the game" and "bear in mind" (the idiom "bear in mind" stays). The judged samples are unchanged (none of their right highlights was hidden).

## Re-running

```
FILTER_AUDIT_OUT=/tmp/hl_before.jsonl flutter test tools/filter_audit/dump_filters_test.dart   # on the old code
FILTER_AUDIT_OUT=/tmp/hl_after.jsonl flutter test tools/filter_audit/dump_filters_test.dart    # on the new code
python3 tools/filter_audit/score.py /tmp/hl_before.jsonl /tmp/hl_after.jsonl
FILTER_AUDIT_BOOKS=pg-16,pg-1448,pg-236 FILTER_AUDIT_OUT=… flutter test tools/filter_audit/dump_filters_test.dart
python3 tools/filter_audit/score.py /tmp/ho_before.jsonl /tmp/ho_after.jsonl tools/filter_audit/holdout_sample.tsv
FILTER_AUDIT_BOOKS=pg-146,pg-289,pg-12 FILTER_AUDIT_OUT=… flutter test tools/filter_audit/dump_filters_test.dart
python3 tools/filter_audit/score.py /tmp/new_before.jsonl /tmp/new_after.jsonl tools/filter_audit/fresh_sample.tsv
```
A dump of the 12 books takes about a minute. `sample.py` draws a new sample from a dump for judging.
