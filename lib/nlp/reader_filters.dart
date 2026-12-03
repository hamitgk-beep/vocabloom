/// Which dictionary matches the reader's filters underline (filter audit, December 2026).
///
/// The phrase matcher finds every dictionary expression whose words are in a sentence. Many of them are not
/// the expression there: "I wish" and "too late" are listed as idioms but are ordinary words, "closed his
/// eyes" is literal far more often than "close one's eyes" (ignore), "Uncle" in "said Uncle Wiggily" is a
/// name, "well" in "very well" is no discourse marker. The audit of 12 library books
/// (tools/filter_audit/REPORT.md) measured how often each filter was right and these rules remove the
/// commonest wrong underlines. The dictionary is not changed: a tapped word still opens its own meaning,
/// and the expressions stay in the dictionary search.
library;

import 'text.dart';

/// Whether the reader underlines expression [e] matched on tokens [idx] of paragraph [text].
/// [sentences] are the paragraph's [sentenceRanges]. [phraseStarts] are the tokens where another expression
/// of the paragraph begins: a prepositional phrase, discourse marker or chunk of two or more words.
bool readerShows(Expr e, String text, List<Token> toks, List<int> idx, List<(int, int)> sentences, {Set<int> phraseStarts = const {}}) {
  if (idx.isEmpty) return true;
  final c = _Context(text, toks, idx, sentences);
  final phrase = e.phrase.toLowerCase();
  if (idx.length > 1 && !_oneClause(e, text, toks, idx)) return false;
  if (idx.length > 1 && !_articlesFit(e, toks, idx)) return false;
  if (idx.length > 1 && !_wordTypes.contains(e.cat) && !c.heading && c.hasName) return false;
  switch (e.cat) {
    case 'idioms':
      if (hiddenIdioms.contains(phrase)) return false;
      // "he would not open his mouth" (say nothing) is the idiom; "she opened her mouth wide" is not
      if (phrase == "open one's mouth" && !c.negatedBefore) return false;
      // "all along the path" is "along the path"; "knew it all along" is the idiom
      if (phrase == 'all along' && c.wordAfter != null && (_determiners.contains(c.wordAfter) || _locationPrepositions.contains(c.wordAfter))) {
        return false;
      }
      // "Tiger Lily is just the same": alike; the idiom is "I'll go, just the same" (all the same)
      if (phrase == 'just the same' && c.wordBefore != null && (_beGet.contains(c.wordBefore) || const {'look', 'looks', 'looked', 'seem', 'seems', 'seemed', 'feel', 'felt', 'remain', 'remained', 'stay', 'stayed'}.contains(c.wordBefore))) {
        return false;
      }
      // "gave her his hand" is a handshake; the idiom is "give someone a hand"
      if (phrase == 'give someone a hand' && !idx.any((i) => toks[i].lower == 'a')) return false;
      // "we can't stand up": the legs, not "can't stand" (dislike)
      if (phrase == "can't stand" && c.wordAfter == 'up') return false;
      // "all set free", "we all set out": "all" + "set"
      if (phrase == 'all set' && const {'free', 'out', 'off', 'to', 'about', 'up', 'down', 'forth'}.contains(c.wordAfter)) return false;
    case 'prepositional_phrases':
      if (_hiddenPrepositional.contains(phrase)) return false;
      // "to it", "on that", "in this": a preposition and a pronoun are no fixed expression
      final w = phrase.split(' ');
      if (w.length == 2 && _pronounObjects.contains(w[1])) return false;
      // "in all" (altogether) closes its clause; "in all this country" is "in" + "all this country"
      if (phrase == 'in all' && !c.endsClause) return false;
      // "she knew as well as I did": a comparison, not "as well as" (and also)
      if (phrase == 'as well as' && _comparisonNext.contains(c.wordAfter)) return false;
    case 'phrasal_verbs':
      if (_hiddenPhrasal.contains(phrase)) return false;
      // "giving the orders in", "Thornton's hand in his teeth": after a determiner or a name's "'s" the
      // first word is a noun, not the verb
      final before = c.wordBefore;
      if (before != null && !before.endsWith("'s") && _nounDeterminers.contains(before)) return false;
      if (before != null && c.nameBefore) return false;
      // "sat on the bench", "came through the door", "ran down the steps": a verb of moving or resting and a
      // preposition with its place, not the phrasal verb ("sit on" a secret, "come through" an illness).
      // "went on the Badger" (went on speaking) and "go through the papers" are left alone.
      final pw = phrase.split(' ');
      if (pw.length == 2 && c.wordAfter != null && !(c.wordAfter == 'a' && _degreeAfterA.contains(c.secondWordAfter))) {
        final place = _placeVerbs.contains(pw[0]) && _placeParticles.contains(pw[1]) && !(pw[0] == 'go' && (pw[1] == 'through' || pw[1] == 'on')) ||
            const {'stand', 'sit', 'lie'}.contains(pw[0]) && pw[1] == 'by';
        if (place && _placeStarts.contains(c.wordAfter)) return false;
      }
      // "I've fallen by this time", "go on by the way", "stay in the morning": the preposition opens a
      // phrase of its own (time, way, manner), so it is not the verb's particle. Checked two ways: another
      // dictionary expression starts at the preposition ("by the way", "at last", "in time"), or a time word follows.
      if (pw.length == 2 && idx.length == 2 && _openingPrepositions.contains(pw[1])) {
        if (phraseStarts.contains(idx[1])) return false;
        final a = c.wordAfter, a2 = c.secondWordAfter;
        // not after "at", "for", "with", "about", "into", "after", "through": "look at the time", "wait for the
        // morning", "think about that day" and "gone through that day" take the time as their object
        if (const {'by', 'in', 'on', 'till', 'until', 'since', 'before', 'during', 'within'}.contains(pw[1]) &&
            (_timeWords.contains(a) || _timeDeterminers.contains(a) && _timeNouns.contains(a2))) {
          return false;
        }
      }
      // "stood for a long time": how long, not "stand for" (mean, tolerate)
      if (pw.length == 2 && pw[1] == 'for' && c.wordAfter != null &&
          ((c.wordAfter == 'a' || c.wordAfter == 'an') && _durationAfterA.contains(c.secondWordAfter) || _durations.contains(c.wordAfter))) {
        return false;
      }
    case 'discourse_markers':
      if (_edgeMarkers.contains(phrase) && !(c.startsClause && c.endsClause)) return false;
      if (_sideMarkers.contains(phrase) && !(c.startsClause || c.endsClause)) return false;
      if (_endMarkers.contains(phrase) && !c.endsClause) return false;
      // "a sort of fairy", "all kinds of fortunes": the noun, not the hedge "sort of"
      if ((phrase == 'sort of' || phrase == 'kind of') &&
          (c.wordBefore != null && _quantifiers.contains(c.wordBefore) || !const {'sort', 'kind'}.contains(toks[idx.first].lower))) {
        return false;
      }
    case 'conjunctions':
      if (!_conjunctionHere(phrase, c)) return false;
    case 'chunks':
      if (_standaloneChunks.contains(phrase) && !(c.startsClause && c.endsClause)) return false;
      if (phrase == 'i see' && !c.endsClause) return false;
      // "as well as we thought": a comparison
      if (phrase == 'as well' && c.wordAfter == 'as') return false;
      // "got used to them" is "get used to", not "used to" (past habit)
      if (phrase == 'used to' && c.wordBefore != null && _beGet.contains(c.wordBefore)) return false;
    case 'polite_phrases':
      // "not at all crushed": a degree word, not the polite answer "Not at all."
      if (phrase == 'not at all' && !(c.startsClause && c.endsClause)) return false;
      // "I'm afraid of him", "I'm afraid to try": fear, not the polite "I'm afraid (that) …"
      if ((phrase == "i'm afraid" || phrase == 'i am afraid') && const {'of', 'to', 'for'}.contains(c.wordAfter)) return false;
    case 'informal_slang':
      if (const {"i'm in", 'you do you', 'my bad', 'you bet'}.contains(phrase) && !(c.startsClause && (c.endsClause || phrase == 'you bet'))) {
        return false;
      }
      // "tongues hanging out", "hung out of the windows": literal; the slang is "hang out with friends"
      if (phrase == 'hang out' && !const {'with', 'together'}.contains(c.wordAfter)) return false;
      // "the challenge of bucks in the jungle": deer; the slang is money ("ten bucks", "a few bucks")
      if ((phrase == 'bucks' || phrase == 'buck') && !(c.wordBefore != null && (_moneyCounts.contains(c.wordBefore) || RegExp(r'^\d').hasMatch(c.wordBefore!)))) {
        return false;
      }
    case 'irregular_verbs':
      // "the left", "a bit", "to lay": a noun after a determiner, or the base form of another verb
      final b = c.wordBefore;
      if (b != null && (_determiners.contains(b) || const {'little', 'tiny'}.contains(b))) return false;
      if (b != null && (b == 'to' || _modals.contains(b)) && const {'lay', 'found', 'saw', 'bore', 'ground', 'wound', 'fell', 'felt'}.contains(toks[idx.first].lower)) {
        return false;
      }
  }
  return true;
}

/// Whether the matched words stand in one clause: no punctuation between two neighbouring words
/// ("Oh, my", "look, for instance", "poacher turned, gamekeeper"), and no full stop, quote, colon or
/// dash in a gap ("serve you, ma'am; I am right"). Only conjunctions ("either a fox, a hawk, or …")
/// and binomials take a comma in a gap.
bool _oneClause(Expr e, String text, List<Token> toks, List<int> idx) {
  for (var k = 1; k < idx.length; k++) {
    final between = text.substring(toks[idx[k - 1]].end, toks[idx[k]].start);
    if (between.trim().isEmpty) continue;
    if (_hardGap.hasMatch(between)) return false;
    if (between.contains(',') && (idx[k] == idx[k - 1] + 1 || (e.cat != 'conjunctions' && e.cat != 'binomials'))) return false;
  }
  return true;
}

final _hardGap = RegExp(r'''[.;:!?"“”()\[\]…—–]|--|\s-\s|['‘’]\s|\s['‘’]''');

/// The articles of the dictionary form and of the text agree: "a" / "an" for "a" / "an", "the" for
/// "the" ("ring a bell" is not "ring the bell", "at the moment" is not "at that moment", "have a word"
/// is not "had no word"). A possessive stands for "a" / "an" ("keep an eye on": "kept his eye on"), and
/// any determiner for an article in a collocation ("keep a promise": "kept his promise").
bool _articlesFit(Expr e, List<Token> toks, List<int> idx) {
  final pat = [for (final p in e.pattern) if (!_placeholders.contains(p)) p];
  if (pat.length != idx.length) return true;
  for (var k = 0; k < pat.length; k++) {
    final p = pat[k];
    if (p != 'a' && p != 'an' && p != 'the') continue;
    final w = toks[idx[k]].lower;
    if (w == p) continue;
    if (w == 'a' || w == 'an') {
      if (p == 'the') return false;
      continue;
    }
    if (w == 'the') return false;
    if (p != 'the' && _possessives.contains(w)) continue;
    if (e.cat != 'collocations') return false;
  }
  return true;
}

const _placeholders = {'sb', 'sth', 'someone', 'something'};
const _possessives = {'my', 'your', 'his', 'her', 'its', 'our', 'their'};

class _Context {
  final String text;
  final List<Token> toks;
  final List<int> idx;
  final List<(int, int)> sentences;
  _Context(this.text, this.toks, this.idx, this.sentences);

  int _sentenceOf(int t) {
    for (var i = 0; i < sentences.length; i++) {
      if (toks[t].start < sentences[i].$2) return i;
    }
    return sentences.length - 1;
  }

  late final int sentence = _sentenceOf(idx.first);
  late final int sFirst = () {
    var a = idx.first;
    while (a > 0 && _sentenceOf(a - 1) == sentence) {
      a--;
    }
    return a;
  }();
  late final int sLast = () {
    var b = idx.last;
    while (b + 1 < toks.length && _sentenceOf(b + 1) == sentence) {
      b++;
    }
    return b;
  }();

  /// Whether a punctuation mark stands right before the expression, or it opens its sentence.
  late final bool startsClause = idx.first == sFirst || _mark.hasMatch(text.substring(toks[idx.first - 1].end, toks[idx.first].start));

  /// Whether a punctuation mark stands right after the expression, or it closes its sentence.
  late final bool endsClause = idx.last == sLast || _mark.hasMatch(text.substring(toks[idx.last].end, toks[idx.last + 1].start));

  /// The word right before / after the expression in the same clause, or null.
  String? get wordBefore => startsClause ? null : toks[idx.first - 1].lower;
  String? get wordAfter => endsClause ? null : toks[idx.last + 1].lower;

  /// The second word after the expression, when no mark comes between.
  String? get secondWordAfter {
    if (endsClause) return null;
    final j = idx.last + 1;
    if (j + 1 >= toks.length || j + 1 > sLast || _mark.hasMatch(text.substring(toks[j].end, toks[j + 1].start))) return null;
    return toks[j + 1].lower;
  }

  /// A name with "'s" right before the expression ("Thornton's hand in"), not "it's" or "he's".
  bool get nameBefore {
    if (startsClause) return false;
    final t = toks[idx.first - 1];
    return t.lower.endsWith("'s") && _capital(t.text) && !_iForms.contains(t.lower) &&
        !const {"it's", "he's", "she's", "that's", "there's", "what's", "who's", "here's", "where's", "let's"}.contains(t.lower);
  }

  /// A negation in the three words before the expression ("would not open his mouth").
  late final bool negatedBefore = () {
    for (var i = idx.first - 1; i >= sFirst && i >= idx.first - 3; i--) {
      final w = toks[i].lower;
      if (const {'not', 'never', 'hardly', 'scarcely', 'without', 'nobody', 'no'}.contains(w) || w.endsWith("n't")) return true;
    }
    return false;
  }();

  /// A heading ("When the Sun Went Down"): most of its words start with a capital.
  late final bool heading = () {
    final n = sLast - sFirst + 1;
    if (n < 2) return false;
    var caps = 0;
    for (var i = sFirst; i <= sLast; i++) {
      if (_capital(toks[i].text)) caps++;
    }
    return caps * 10 >= n * 7;
  }();

  /// A capitalised word inside the expression, or a capital first word in the middle of a clause:
  /// a name or a title ("said Uncle Wiggily", "the White Rabbit", "Chuck off").
  late final bool hasName = () {
    for (var k = 0; k < idx.length; k++) {
      final t = toks[idx[k]];
      if (!_capital(t.text) || _upperWord(t.text) || _iForms.contains(t.lower)) continue;
      if (k > 0 || !startsClause) return true;
    }
    return false;
  }();
}

bool _capital(String w) => w.isNotEmpty && w[0] != w[0].toLowerCase();
bool _upperWord(String w) => w.length > 1 && w == w.toUpperCase();

/// A mark that ends or cuts a clause ("," ";" ":" "." "!" "?" quotes, brackets, dashes).
final _mark = RegExp(r'''[,;:.!?"“”‘’()\[\]…—–]|--|\s-\s|^\s*'|'\s*$''');

const _iForms = {'i', "i'm", "i'll", "i've", "i'd"};

/// Filters that mark single words by what they are (any "said" is a form of "say").
const _wordTypes = {'irregular_verbs', 'confusables', 'false_friends', 'uk_us', 'modal_verbs'};

const _determiners = {'a', 'an', 'the', 'my', 'your', 'his', 'her', 'its', 'our', 'their', 'this', 'that', 'these', 'those', 'every', 'each', 'no'};
const _quantifiers = {..._determiners, 'all', 'what', 'some', 'any', 'one', 'another', 'such', 'which', 'many', 'several', 'other', 'same', 'strange', 'new', 'different', 'queer', 'curious', 'funny'};
const _modals = {'can', 'could', 'may', 'might', 'must', 'shall', 'should', 'will', 'would', "won't", "can't", "couldn't", "wouldn't", "shouldn't"};
const _beGet = {'be', 'am', 'is', 'are', 'was', 'were', 'been', 'being', 'get', 'gets', 'got', 'gotten', 'getting', "i'm", "you're", "he's", "she's", "it's", "we're", "they're"};
const _pronounObjects = {'it', 'that', 'this', 'them', 'him', 'her', 'me', 'us', 'these', 'those'};
const _comparisonNext = {'i', 'you', 'he', 'she', 'we', 'they', 'it', 'if', 'ever', 'before', 'usual', 'possible', 'anyone', 'anybody'};
const _objectPronouns = {'him', 'them', 'me', 'us', 'it'};

/// Discourse markers that are one only on their own between punctuation: "Well, sir", "Still, …";
/// not "very well", "still closed", "right in the middle", "besides him".
const _edgeMarkers = {'well', 'right', 'still', 'now', 'so', 'then', 'besides', 'however', 'why', 'look', 'listen', 'say', 'there', 'oh well'};

/// Markers with punctuation on at least one side: "…, you know." "You see, …"; not "when you see".
const _sideMarkers = {'you know', 'you see', 'i mean', 'mind you', 'let me see', 'that said', 'i say'};

/// Markers that close their clause: "after all, …"; not "after all the trouble".
const _endMarkers = {'after all', 'at any rate', 'anyway', 'for instance', 'for example'};

/// Chunks that are a whole utterance: "After you!", "Good for you!"; not "I'm after you", "not good for you".
const _standaloneChunks = {'how do you do', 'after you', 'good for you', 'you first', 'will do', 'it happens', 'here you are', 'me too', 'me neither', 'that\'s it', 'why not', 'no way'};

bool _conjunctionHere(String phrase, _Context c) {
  final next = c.wordAfter;
  switch (phrase) {
    // "so big", "was so.", "so much": the adverb
    case 'so':
      if (next == null) return false;
      return !const {'much', 'many', 'far', 'long', 'few', 'little', 'very', 'big', 'large', 'small', 'great', 'good', 'bad', 'well', 'often', 'soon', 'quickly', 'slowly', 'hard', 'fast', 'near', 'happy', 'glad', 'sorry', 'tired', 'afraid', 'sure', 'kind', 'busy', 'still', 'loud', 'high', 'deep', 'dark', 'cold', 'hot', 'strange', 'pretty', 'beautiful', 'dear', 'easy', 'easily', 'badly', 'too', 'to', 'as', 'that'}.contains(next) &&
          !next.endsWith('ly');
    // "the day before.", "after giving", "after him": a preposition or an adverb
    case 'before' || 'after' || 'till' || 'until' || 'since':
      if (next == null) return false;
      return !next.endsWith('ing') && !_objectPronouns.contains(next);
    // "once or twice", "once more", "once upon a time": the adverb
    case 'once':
      if (next == null) return false;
      return !const {'or', 'more', 'again', 'upon', 'in', 'a', 'an', 'the', 'and', 'for', 'too', 'only', 'at', 'before', 'already'}.contains(next);
    // "not yet", "yet another": the adverb; the conjunction opens its clause
    case 'yet':
      return c.startsClause || c.wordBefore == 'and' || c.wordBefore == 'but';
  }
  return true;
}

/// Phrasal-verb entries that are not phrasal verbs in running text.
const _hiddenPhrasal = {'out in'};

/// Words after which a phrasal verb's first word is a noun ("the orders in", "his hand in"). "her", "that"
/// and "this" are left out: "told her to sit down", "the dog that came back".
const _nounDeterminers = {'a', 'an', 'the', 'my', 'your', 'his', 'its', 'our', 'their', 'every', 'each', 'no', "one's"};

/// "sit up a little", "run down a bit": a degree, not a place.
const _degreeAfterA = {'little', 'bit', 'few', 'lot', 'moment', 'minute', 'while', 'good', 'great', 'long', 'second', 'trifle'};
const _durationAfterA = {'long', 'moment', 'minute', 'while', 'second', 'few', 'little', 'short', 'day', 'week', 'year', 'month', 'time', 'fortnight', 'hour', 'instant'};
const _durations = {'hours', 'days', 'years', 'weeks', 'minutes', 'months', 'ages', 'ever'};

/// Verbs of moving and resting, and the prepositions that give them a place ("sat on the bench").
const _placeVerbs = {
  'sit', 'stand', 'lie', 'sleep', 'go', 'come', 'walk', 'run', 'step', 'fall', 'climb', 'jump', 'drive', 'speed', 'lead', 'burn',
  'rush', 'hurry', 'ride', 'fly', 'swim', 'crawl', 'creep', 'march', 'wander', 'float', 'hop', 'dash', 'slip', 'sink',
  'live', 'dwell', 'stay', 'hide', 'rest', 'play', 'travel', 'sail',
};
const _moneyCounts = {
  'a', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'twenty', 'fifty', 'hundred', 'thousand',
  'few', 'couple', 'extra', 'quick', 'million', 'big',
};
/// Particles that are also prepositions and can open a phrase of their own ("by this time"); "up", "out",
/// "off", "down", "away", "back" and "over" are left out ("ran out of breath" keeps "run out", "hand it over here"
/// keeps "hand over").
const _openingPrepositions = {
  'by', 'at', 'in', 'on', 'for', 'with', 'into', 'through', 'after', 'before', 'till', 'until', 'since', 'about', 'under',
  'across', 'along', 'around', 'round', 'during', 'within',
};
const _timeWords = {'now', 'then', 'night', 'noon', 'dawn', 'daybreak', 'midnight', 'sunset', 'sunrise', 'nightfall', 'daylight', 'tomorrow', 'yesterday', 'today', 'tonight'};
const _timeDeterminers = {'this', 'that', 'the', 'a', 'each', 'every', 'next', 'last', 'such', 'any', 'some', 'no'};
const _timeNouns = {'time', 'times', 'moment', 'morning', 'evening', 'night', 'day', 'hour', 'minute', 'afternoon', 'week', 'year', 'month', 'while'};
const _placeParticles = {'in', 'on', 'through', 'up', 'down', 'at', 'onto', 'along'};
const _placeStarts = {'a', 'an', 'the', 'my', 'your', 'his', 'her', 'its', 'our', 'their', 'this', 'that', 'these', 'those', 'bed'};
const _locationPrepositions = {'on', 'in', 'over', 'under', 'along', 'across', 'through', 'by', 'at', 'upon'};

/// Prepositional-phrase entries that are ordinary places and things in running text ("in the house",
/// "on the table") rather than fixed expressions ("at last", "in spite of").
const _hiddenPrepositional = {
  'in the hand', 'at the door', 'in the air', 'on the side', 'on the ground', 'in the house', 'in the pocket', 'in the moment',
  'in a corner', "on one's head", 'on the floor', 'in the room', 'in the dark', 'over the head', 'on the edge', 'on the table',
  'on the road', 'in the green', 'to the left', 'on the door', 'in the red', 'on the stand', 'in the field', 'down the road',
  'in the ground', 'down under', 'on the nose', 'over the fence', 'at the corner', 'on the deck', 'in the wind', 'in the rough',
  'on the inside', 'on the outside', 'in the bed', 'in green', 'to the south', 'in a box', 'on the surface', 'over the edge',
  'in the road', 'on the beach', 'in the hospital', 'in color', 'in court', "in one's teeth", 'down the middle', 'up the river',
  'in the black', 'up to the chin', "up to one's chin", 'on hold', 'in on', 'over the hill', 'in the open',
  'up here', 'over here', 'in two', 'in half',
};

/// Idiom entries that are ordinary words in running text: compositional phrases ("long time", "other side"),
/// sentence starters ("I wish", "I'll tell you"), polite formulas that belong to other filters ("thank you"),
/// and expressions whose literal use is far commoner than the idiom in stories ("closed his eyes",
/// "shut his mouth", "open the door"). Chosen by hand from the 788 idioms found in the audit's 12 books.
const hiddenIdioms = {
  // sentence starters, interjections and formulas
  'i wish', "i'll tell you", "i'll be", 'i fear', 'i love you', "i'd say", "i'll say", 'i tell a lie', 'thank you', 'oh my',
  'good morning', 'bless you', "don't worry", 'just a minute', 'one moment', 'this minute', 'guess what', 'say again',
  'come again', 'watch it', 'wait for it', 'heads up', 'hands up', 'are you deaf', 'bite me', 'me three', 'kind regards',
  'kindest regards', "that's what she said", "what's up", 'you lot', "you shouldn't have", 'you man', 'can\'t wait',
  'what was someone thinking', 'good god', 'my bad', 'and such', 'and finally', 'and so forth', 'and change', 'good and',
  'fact is', 'even then', 'once again', 'as ever', 'as anything', 'not quite', 'so long as', 'in order', 'meant to',
  'get used', 'but good', 'along about', 'north of',
  // compositional: the words mean what they say
  'piece of someone', 'little girl', 'long time', 'say uncle', 'other side', 'my foot', 'my eye', 'one side', 'too late',
  'be a man', 'go to sleep', 'the finger', 'white rabbit', 'eat it', 'little old', 'good boy', 'last word', 'other man',
  'like a man', 'on the other side of', 'on top', 'on top of', 'the devil', 'one after another', 'go straight', 'my love',
  'have a bite', 'open wide', 'wide open', 'up against', 'lose it', 'day out', 'main street', 'number one', 'some old',
  'some people', 'catch it', 'cut it', 'go far', 'go fish', 'going away', 'high up', 'party to', 'push it', 'all good',
  'at the door of', 'better place', 'big boy', 'big boys', 'buy it', 'dead silence', 'in deep', 'king of beasts',
  'last thing', 'locked up', 'long run', 'no chance', 'rainy day', 'sit still', 'stuck up', 'all wet', 'come first',
  'get lost', 'get wet', 'go to sea', 'go wrong', 'keep someone busy', 'little hand', 'lose patience', 'make a grab',
  'no such thing', 'on the horn', 'over the top', 'pot of gold', 'step back', 'take a turn', 'under the table',
  'well done', 'around the corner', 'bad word', 'big head', 'blue ribbon', 'catch a glimpse', 'deep down', 'get better',
  'get late', 'go downhill', 'good run', 'good times', 'hear voices', 'keep quiet', 'push one\'s way', 'red light',
  'save it', 'stuck on', 'take a breath', 'take a nap', 'take the reins', 'turn upside down', 'write the book',
  'back of one\'s hand', 'bad business', 'big fat', 'big fish', 'break a leg', 'bring home', 'chase one\'s tail',
  'climb the ladder', 'cup of tea', 'day or night', 'dead on', 'draw a line', 'end of the line', 'fighting spirit',
  'for the book', 'get fresh', 'go a long way', 'go wild', 'happy place', 'have a moment', 'hear things', 'hold a light',
  'hold the reins', 'hot water', 'in business', 'keep watch', 'leave it alone', 'live rough', 'long arm', 'long finger',
  'long green', 'long hour', 'lost on', 'middle of the road', 'night out', 'open doors', 'piece of cake', 'a piece of cake',
  'red ink', 'strange bird', 'suck it', 'take a bite', 'take a dare', 'take a walk', 'the finest', 'throw stones',
  'tread on one\'s toes', 'weigh anchor', 'white bread', 'a mite', 'added value', 'at the feet of',
  'be mother', 'big old', 'big tent', 'break open', 'break the habit', 'break the sabbath', 'bunny hop', 'buried treasure',
  'catch flies', 'chuck it', 'clear the table', 'cold cash', 'dead heat', 'do the talking', 'donkey\'s ears', 'eat one\'s own',
  'every last', 'expose oneself', 'eyes on the ground', 'fill one\'s hand', 'get a leg up', 'get high', 'get started',
  'get the word out', 'get to one\'s feet', 'give a hand', 'go down the road', 'go free', 'go nowhere', 'go walking',
  'gone fishing', 'good girl', 'good job', 'good sense', 'grand total', 'gray hat', 'grow cold', 'hang a leg', 'hard ever',
  'have an accident', 'heavy foot', 'high ground', 'hot stuff', 'lead nowhere', 'little head', 'live on the edge',
  'live one', 'make a leg', 'make strange', 'merry men', 'other half', 'paint a picture', 'play games', 'public eye',
  'put someone hip', 'queer street', 'ray of light', 'real live', 'round of applause', 'run late', 'saw wood', 'say grace',
  'screwed up', 'small change', 'snake eyes', 'soaking wet', 'something awful', 'sound asleep', 'speak like a book',
  'square on', 'square one', 'sunday driver', 'swim like a fish', 'take a bath', 'take a deep breath', 'take a picture',
  'take ill', 'take the road', 'take to the bank', 'take up a collection', 'talk about the weather', 'tell fortunes',
  'touch oneself', 'two cents', 'up front', 'walk the floor', 'wash one\'s hands', 'way of thinking', 'whole cloth',
  'yellow light', 'any old', 'have done with', 'cut someone dead', 'what\'s what', 'have a heart', 'come right',
  'carried away', 'give someone one\'s head', 'look over one\'s shoulder', 'see things', 'make good', 'say one\'s prayers',
  'lay one\'s head',
  // body and household actions: literal in stories far more often than idiomatic
  'open the door', 'close the door', "close one's eyes", "shut one's eyes", "shut one's mouth",
  "dry one's eyes", "hold one's breath", "scratch one's head", "rub one's hands together", "put one's hand in one's pocket",
  "raise one's voice", "spread one's wings", "stand on one's head", "over one's head", 'up in the air', 'turn the corner',
  'gnash one\'s teeth', 'foam at the mouth', 'froth at the mouth', 'roll one\'s eyes', 'bite one\'s nails', 'take a step',
  "take one's medicine", 'join hands',
  // things and people named by an adjective and a noun: literal in stories ("the big guns", "black hats",
  // "deep water", "the loose end of the rope"); second audit round, December 2026
  'big gun', 'black hat', 'deep water', 'loose end', 'loose ends', 'green light', 'old hat', 'old hand',
  'free hand', 'heavy hand', "horse's mouth", 'bad egg', 'hot potato', 'wooden spoon', 'young blood', 'little mad',
  'high summer', 'one second', 'big hand', 'long drink', 'fourth wall', 'rolling stone', 'all eyes', 'hold water',
  'get right', 'fly low', 'and his mother', 'place to be', 'ear to the ground',
};
