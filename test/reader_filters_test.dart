// Reader filter audit (tools/filter_audit/REPORT.md): what the reader underlines with a filter on.
//
// The Reddy Fox sentences are from "The Adventures of Reddy Fox" by Thornton W. Burgess (public domain in the US;
// removed from the library on 2026-12-07: not yet public domain in Turkey), the ones Hamit reported. The Alice line is from "Alice's Adventures in
// Wonderland" (public domain, pg-11); the others were written for this test.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/ai/key_ai.dart';
import 'package:kelime_okur/app_state.dart';
import 'package:kelime_okur/data/dict_db.dart';
import 'package:kelime_okur/data/user_db.dart';
import 'package:kelime_okur/ui/paragraph_view.dart';
import 'package:sqlite3/sqlite3.dart';

late AppState app;

/// The expressions of category [cat] the reader underlines in [text], as "phrase: words".
Set<String> underlined(String text, String cat) {
  final a = analyze(app, text);
  final out = <String>{};
  for (var i = 0; i < a.tokens.length; i++) {
    for (final m in a.expressionsAt(app, i)) {
      if (m.expr.cat == cat) out.add('${m.expr.phrase}: ${[for (final t in m.tokens) a.tokens[t].text].join(' ')}');
    }
  }
  return out;
}

/// The grammar structures of filter [cat] in [text], as "key: words".
Set<String> grammar(String text, String cat) {
  final a = analyze(app, text);
  return {
    for (final g in a.grammar(app))
      if (g.cat == cat) '${g.key}: ${[for (final t in g.tokens) a.tokens[t].text].join(' ')}',
  };
}

void main() {
  setUpAll(() {
    final d = DictDb()..db = sqlite3.open('assets/dict.db', mode: OpenMode.readOnly);
    d.load();
    final u = UserDb.open(Directory.systemTemp.createTempSync('vocabloom_filters'));
    app = AppState(d, u)..localAi = KeyAi(u);
    app.enabledCats = allCategories.map((c) => c.id).toSet();
  });

  group('idioms: the ordinary phrases of the report are not underlined', () {
    for (final s in [
      'Jimmy Skunk chuckled. "I wish he would!" said he.',
      'He would not notice the train until he was on the bridge and it was too late, as had been the case with the young hound.',
      '"I feel just like a good run today," said he, and trotted off.',
      "Reddy Fox, taking a nap on the edge of the Green Forest, heard Bowser's big, deep voice.",
      'The long train roared past, and Reddy closed his eyes to shut out the dust and smoke.',
      'Now when Farmer Brown\'s boy heard about the boldness of Reddy Fox, he shut his mouth tight in a way that was unpleasant to see.',
      'Just as old Granny Fox had done with the young hound, Reddy allowed Bowser to get very near him.',
      'And Reddy Fox had the habit. Oh, my, yes!',
      'The bell rang, and she went to ring the bell again.',
    ]) {
      test(s, () => expect(underlined(s, 'idioms'), isEmpty));
    }
  });

  test('idioms: real idioms in the same book stay underlined', () {
    expect(underlined('When anyone mentioned Bowser the Hound, Reddy would turn up his nose and say: "Pooh!"', 'idioms'),
        contains("turn up one's nose: turn up his nose"));
    expect(underlined('"He comes to grief, however fleet, Who doesn\'t watch his flying feet.', 'idioms'), contains('come to grief: comes to grief'));
    expect(underlined('"When I\'ve had a good run, I\'ll play a trick on him so that he will lose my track."', 'idioms'),
        {'play a trick on: play a trick on'});
    expect(underlined('He would not open his mouth in reply to anything that was said to him.', 'idioms'), contains("open one's mouth: open his mouth"));
    expect(underlined('She opened her mouth wide and sang.', 'idioms'), isEmpty);
    expect(underlined('Bowser was sniffing at every bush and all along the Lone Little Path.', 'idioms'), isEmpty);
    expect(underlined('I knew it all along.', 'idioms'), {'all along: all along'});
  });

  test('an expression does not take words from both sides of a comma or a quote', () {
    expect(underlined('Now look, for instance, at the way they serve dogs.', 'phrasal_verbs'), isNot(contains('look for: look for')));
    expect(underlined('Johnny knew just how Reddy must feel, for he had had many narrow escapes.', 'phrasal_verbs'), isNot(contains('feel for: feel for')));
    expect(underlined('He was not likely to be put off by that.', 'phrasal_verbs'), contains('put off: put off'));
  });

  test('matcher: "only" is not "on", "better" is not "bet", "best" is not "well"', () {
    expect(underlined('If you had only thought of it!', 'phrasal_verbs'), isNot(contains('have on: had only')));
    expect(underlined('"You better look out."', 'informal_slang'), isEmpty);
    expect(underlined('We are doing our very best to get along.', 'discourse_markers'), isEmpty);
  });

  test('discourse markers: "Well, sir" is one, "very well" is not', () {
    expect(underlined('"Well, sir, we can\'t drive over that tree."', 'discourse_markers'), contains('well: Well'));
    expect(underlined('I felt myself well supplied with arms.', 'discourse_markers'), isEmpty);
    expect(underlined('An hour passed, and the door was still closed.', 'discourse_markers'), isEmpty);
  });

  test('a name is not an expression: "said Uncle Wiggily", "the White Rabbit"', () {
    expect(underlined('"Sure enough," said Uncle Wiggily, as he hopped over.', 'idioms'), isNot(anyElement(startsWith('say uncle'))));
    expect(underlined('The King looked anxiously at the White Rabbit.', 'idioms'), isEmpty);
  });

  test('irregular verbs: "the left" and "a bit" are no verb forms', () {
    expect(underlined('Our road turned sharp to the left.', 'irregular_verbs'), isEmpty);
    expect(underlined('He left the room.', 'irregular_verbs'), contains('leave: left'));
  });

  test('grammar: the words after a closed quotation are read on their own', () {
    const s = "'Who are YOU?' said the Caterpillar.";
    expect(grammar(s, 'g_passive'), isEmpty);
    expect(grammar(s, 'g_tenses'), containsAll(['simple_present: are', 'simple_past: said']));
    expect(grammar('"So she had," cried Scrooge.', 'g_tenses'), isNot(contains('past_perfect: had cried')));
  });

  test('grammar: no "on turning", no comparative in "had better", no relative clause in "so smart that"', () {
    expect(grammar("'What else have you got?' he went on, turning to Alice.", 'g_gerund_inf'), isEmpty);
    expect(grammar('I think you had better stay at home.', 'g_comparison'), isEmpty);
    expect(grammar('He thought himself so smart that he could do just what he pleased.', 'g_relative'), isEmpty);
    expect(grammar('The road that led to the village was long.', 'g_relative'), isNotEmpty);
  });

  test('grammar: a conditional without a comma finds its main clause', () {
    expect(grammar('"If I don\'t look out I\'ll be run over."', 'g_conditionals'), {"cond_1: If don't look I'll be run"});
  });

  group('second audit round: phrasal verbs', () {
    test('a verb of moving or resting with a place is not the phrasal verb', () {
      expect(underlined('There was a woman sitting on the ground.', 'phrasal_verbs'), isNot(contains('sit on: sitting on')));
      expect(underlined('Ben came through the door in the wall.', 'phrasal_verbs'), isNot(contains('come through: came through')));
      expect(underlined('Tinette ran down the steps.', 'phrasal_verbs'), isNot(contains('run down: ran down')));
      expect(underlined('She stood by the table.', 'phrasal_verbs'), isNot(contains('stand by: stood by')));
      expect(underlined('He lay in bed and listened.', 'phrasal_verbs'), isNot(contains('lie in: lay in')));
      expect(underlined('He stood for a long time before the glass.', 'phrasal_verbs'), isNot(contains('stand for: stood for')));
    });
    test('the real phrasal verbs stay', () {
      expect(underlined('Sit up a little more stiffly, dear!', 'phrasal_verbs'), contains('sit up: Sit up'));
      expect(underlined('He rolled up his shirt sleeves.', 'phrasal_verbs'), contains('roll up: rolled up'));
      expect(underlined('"There, there!" went on the Badger, more kindly.', 'phrasal_verbs'), contains('go on: went on'));
      expect(underlined('They made a new compact to stand by each other.', 'phrasal_verbs'), contains('stand by: stand by'));
      expect(underlined('He sat down and wept.', 'phrasal_verbs'), contains('sit down: sat down'));
      expect(underlined('She put on her spectacles.', 'phrasal_verbs'), contains('put on: put on'));
    });
    test('after a determiner or a name\'s "\'s" the word is a noun', () {
      expect(underlined('Buck seized Thornton\'s hand in his teeth.', 'phrasal_verbs'), isNot(contains('hand in: hand in')));
      expect(underlined('He was giving the orders in whispers.', 'phrasal_verbs'), isNot(contains('order in: orders in')));
    });
  });

  test('second audit round: literal idioms and slang', () {
    expect(underlined('Then the big guns came by.', 'idioms'), isEmpty);
    expect(underlined('Herr Sesemann gave her his hand.', 'idioms'), isEmpty);
    expect(underlined('Tiger Lily is just the same.', 'idioms'), isEmpty);
    expect(underlined('It hurts just the same, whatever done it.', 'idioms'), contains('just the same: just the same'));
    expect(underlined('He lay all along on the elephant\'s back.', 'idioms'), isEmpty);
    expect(underlined('the challenge of bucks in the jungle', 'informal_slang'), isEmpty);
  });

  test('a preposition that opens its own phrase is not the particle ("fallen by this time")', () {
    // Alice's Adventures in Wonderland, chapter I (pg-11), the sentence Hamit reported
    expect(underlined("'I wonder how many miles I've fallen by this time?' she said aloud.", 'phrasal_verbs'), isNot(contains('fall by: fallen by')));
    expect(underlined('Ben Gunn was on deck alone, and as soon as we came on board he began.', 'phrasal_verbs'), isNot(contains('come on: came on')));
    expect(underlined('Every hair of his head stood on end.', 'phrasal_verbs'), isNot(contains('stand on: stood on')));
    // the particle stays when the phrase after it is its object
    expect(underlined('I was drinking in his words and smiling away, as conceited as a cock upon a wall, when, all in a breath, back went his right hand over his shoulder.', 'phrasal_verbs'), contains('drink in: drinking in'));
    expect(underlined('She tried it on her own head.', 'phrasal_verbs'), contains('try on: tried on'));
    expect(underlined("'Hand it over here,' said the Dodo.", 'phrasal_verbs'), contains('hand over: Hand over'));
    expect(underlined('She remembered the number of changes she had gone through that day.', 'phrasal_verbs'), contains('go through: gone through'));
  });
}
