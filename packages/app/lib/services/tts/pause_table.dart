/// What kind of break follows a spoken part. The pause after it is looked up in a [PauseTable], so it can be tuned without
/// re-synthesising any audio (the cached clips carry no silence).
enum Boundary {
  /// The headline (first paragraph of the narration text).
  headline,

  /// A short paragraph with no full stop: a subheading.
  subhead,

  /// The dateline / place line at the start of a story ("ఈనాడు, హైదరాబాద్:").
  placeLine,

  /// A full stop, question or exclamation mark inside a paragraph.
  sentence,

  /// The end of a paragraph.
  paragraph,

  /// Just before a quoted passage starts.
  toQuote,

  /// Just after a quoted passage ends (the attribution follows).
  afterQuote,

  /// A long sentence cut at a comma to fit the model's size limit; the sentence goes on.
  softCut,
}

/// One piece the reader speaks, and the break that follows it.
class NarrationPart {
  const NarrationPart(this.text, this.after);
  final String text;
  final Boundary after;

  @override
  String toString() => '${after.name}: $text';
}

/// Pause (milliseconds) after each kind of [Boundary]. The defaults are the values the owner approved for the Eenadu voice in
/// `tts_day.py` (PAUSE table): sentence 450, paragraph 650, to_quote 300, after_quote 120, place line end 1000, headline 800,
/// subhead 600; a soft cut inside a sentence gets that table's short 150. (Its lower pitch on the place line has no equivalent in
/// the Indic Tiny model, which has no pitch control.)
///
/// Every value is capped at [maxMs] (default 1000) so the look-ahead buffer, which keeps synthesising during a pause, can only
/// gain time from a pause, never lose it; and a pause is divided by the playback speed, so 1.5x speech also gets shorter breaks.
class PauseTable {
  const PauseTable({
    this.headline = 800,
    this.subhead = 600,
    this.placeLine = 1000,
    this.sentence = 450,
    this.paragraph = 650,
    this.toQuote = 300,
    this.afterQuote = 120,
    this.softCut = 150,
    this.maxMs = 1000,
  });

  final int headline, subhead, placeLine, sentence, paragraph, toQuote, afterQuote, softCut;
  final int maxMs;

  /// The approved defaults.
  static const approved = PauseTable();

  /// No pauses at all (for tests and for callers that add their own).
  static const none = PauseTable(
      headline: 0, subhead: 0, placeLine: 0, sentence: 0, paragraph: 0, toQuote: 0, afterQuote: 0, softCut: 0);

  int msFor(Boundary b) {
    final v = switch (b) {
      Boundary.headline => headline,
      Boundary.subhead => subhead,
      Boundary.placeLine => placeLine,
      Boundary.sentence => sentence,
      Boundary.paragraph => paragraph,
      Boundary.toQuote => toQuote,
      Boundary.afterQuote => afterQuote,
      Boundary.softCut => softCut,
    };
    return v.clamp(0, maxMs);
  }

  /// The pause to wait after a part with boundary [b] when speech plays at [speed]x.
  Duration after(Boundary b, {double speed = 1.0}) => Duration(milliseconds: (msFor(b) / (speed <= 0 ? 1.0 : speed)).round());
}
