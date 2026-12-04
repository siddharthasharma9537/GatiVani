import 'package:flutter_test/flutter_test.dart';
import 'package:gativani_app/services/tts/narration_segmenter.dart';
import 'package:gativani_app/services/tts/pause_table.dart';
import 'package:gativani_app/services/tts/sentence_reader.dart';

// Neutral, made-up Telugu test text (no newspaper content).
const seg = NarrationSegmenter();

List<Boundary> kinds(String text) => [for (final p in seg.splitParts(text)) p.after];

class _Out implements SentenceOutput {
  final starts = <(String, int)>[]; // (text, ms since start)
  final sw = Stopwatch()..start();
  @override
  String get label => 'fake';
  @override
  double? get realTimeFactor => null;
  @override
  Future<void> init() async {}
  @override
  Future<void> prepare(String text) async {}
  @override
  Future<void> play(String text) async {
    starts.add((text, sw.elapsedMilliseconds));
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }

  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> setSpeed(double s) async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  group('boundary classification', () {
    test('headline, dateline, sentences, paragraph end', () {
      const t = 'వర్షాలతో జిల్లాలో జనజీవనం అస్తవ్యస్తం\n\n'
          'ఈనాడు, హైదరాబాద్: రాష్ట్రంలో వర్షాలు కురిశాయి. అధికారులు సహాయం అందిస్తున్నారు.';
      final p = seg.splitParts(t);
      expect([for (final x in p) x.after], [Boundary.headline, Boundary.placeLine, Boundary.sentence, Boundary.paragraph]);
      expect(p[1].text, 'ఈనాడు, హైదరాబాద్:');
      expect(p[2].text, 'రాష్ట్రంలో వర్షాలు కురిశాయి.');
    });

    test('a short paragraph without a full stop is a subheading; one with a full stop is body', () {
      const t = 'శీర్షిక ఇక్కడ ఉంది\n\nఇది మొదటి పేరా వాక్యం ఇక్కడ ఉంది.\n\nసహాయ చర్యలు ముమ్మరం\n\nఇది రెండో పేరా వాక్యం ఇక్కడ ఉంది.';
      expect(kinds(t), [Boundary.headline, Boundary.paragraph, Boundary.subhead, Boundary.paragraph]);
    });

    test('a quote: break before it, break after it, quote marks are not spoken, paragraph break wins at the end', () {
      const t = 'శీర్షిక ఇక్కడ ఉంది\n\nముఖ్యమంత్రి మాట్లాడుతూ ఇలా అన్నారు. \'\'ఎవరూ భయపడాల్సిన అవసరం లేదు\'\' అని చెప్పారు.';
      final p = seg.splitParts(t);
      expect([for (final x in p) x.after],
          [Boundary.headline, Boundary.toQuote, Boundary.afterQuote, Boundary.paragraph]);
      expect(p[2].text, 'ఎవరూ భయపడాల్సిన అవసరం లేదు');
      expect(p.any((x) => x.text.contains("''")), false);
    });

    test('a quote that ends the paragraph: the paragraph break wins over the after-quote break', () {
      const t = 'శీర్షిక ఇక్కడ ఉంది\n\nసమావేశం ముగిసిన తర్వాత మంత్రి విలేకరులతో మాట్లాడుతూ ఇలా అన్నారు: “మేము అందరికీ తప్పకుండా సహాయం చేస్తాము, ఎవరూ ఆందోళన చెందవద్దు”';
      expect(kinds(t).last, Boundary.paragraph);
    });

    test('a quote at the very start of a paragraph has no break before it', () {
      const t = 'శీర్షిక ఇక్కడ ఉంది\n\n"మేము తప్పకుండా వస్తాము" అని అతడు అన్నాడు.';
      expect(kinds(t), [Boundary.headline, Boundary.afterQuote, Boundary.paragraph]);
    });

    test('".." is a soft break inside the sentence, not a sentence end', () {
      final p = seg.splitParts('శీర్షిక ఇక్కడ ఉంది\n\nఅతడు వెళ్లి.. తిరిగి వచ్చి ఇంటికి చేరుకున్నాడు.');
      expect(p.length, 2);
      expect(p[1].text, 'అతడు వెళ్లి, తిరిగి వచ్చి ఇంటికి చేరుకున్నాడు.');
    });

    test('a long sentence cut at commas: soft cuts inside, the sentence break at the end', () {
      final long = '${List.generate(30, (i) => 'ఇది పదం సంఖ్య ${i + 1}').join(', ')}.';
      final p = seg.splitParts('శీర్షిక ఇక్కడ ఉంది\n\n$long');
      expect(p.length, greaterThan(2));
      final body = p.sublist(1);
      expect(body.sublist(0, body.length - 1).every((x) => x.after == Boundary.softCut), true);
      expect(body.last.after, Boundary.paragraph);
    });

    test('split() still gives just the texts, in the same order', () {
      const t = 'శీర్షిక ఇక్కడ ఉంది\n\nమొదటి వాక్యం ఇక్కడ ఉంది. రెండో వాక్యం ఇక్కడ ఉంది.';
      expect(seg.split(t), [for (final p in seg.splitParts(t)) p.text]);
    });
  });

  group('pause table', () {
    test('defaults are the approved tts_day.py values', () {
      const t = PauseTable.approved;
      expect(t.msFor(Boundary.sentence), 450);
      expect(t.msFor(Boundary.paragraph), 650);
      expect(t.msFor(Boundary.toQuote), 300);
      expect(t.msFor(Boundary.afterQuote), 120);
      expect(t.msFor(Boundary.placeLine), 1000);
      expect(t.msFor(Boundary.headline), 800);
      expect(t.msFor(Boundary.subhead), 600);
      expect(t.msFor(Boundary.softCut), 150);
    });

    test('capped at maxMs; divided by speed; none is zero', () {
      const t = PauseTable(paragraph: 5000, maxMs: 1000);
      expect(t.msFor(Boundary.paragraph), 1000);
      expect(PauseTable.approved.after(Boundary.sentence, speed: 1.5), const Duration(milliseconds: 300));
      expect(PauseTable.approved.after(Boundary.sentence, speed: 0.75), const Duration(milliseconds: 600));
      for (final b in Boundary.values) {
        expect(PauseTable.none.after(b), Duration.zero);
      }
    });

    test('every default is within the cap and the table covers every boundary', () {
      for (final b in Boundary.values) {
        final ms = PauseTable.approved.msFor(b);
        expect(ms, inInclusiveRange(0, PauseTable.approved.maxMs));
      }
    });
  });

  group('the reader waits the table\'s pause between parts', () {
    const t = PauseTable(headline: 200, placeLine: 100, sentence: 60, paragraph: 150, toQuote: 0, afterQuote: 0, softCut: 0);
    const text = 'శీర్షిక ఇక్కడ ఉంది\n\nఈనాడు, హైదరాబాద్: మొదటి వాక్యం ఇక్కడ ఉంది. రెండో వాక్యం ఇక్కడ ఉంది.';

    test('gaps between starts are at least the pause after the previous part (and not wildly more)', () async {
      final out = _Out();
      final r = SentenceReader(primary: out, pauseTable: t)..load(text);
      await r.play();
      final want = [200, 100, 60]; // after headline, after place line, after the first sentence
      expect(out.starts.length, 4);
      for (var i = 0; i < want.length; i++) {
        final gap = out.starts[i + 1].$2 - out.starts[i].$2 - 10; // minus the 10 ms the fake takes to "play"
        expect(gap, greaterThanOrEqualTo(want[i] - 25), reason: 'gap $i = $gap ms, wanted ${want[i]}');
        expect(gap, lessThan(want[i] + 120), reason: 'gap $i = $gap ms');
      }
    });

    test('speed shortens the pauses', () async {
      final slow = _Out(), fast = _Out();
      final a = SentenceReader(primary: slow, pauseTable: t)..load(text);
      final b = SentenceReader(primary: fast, pauseTable: t)..load(text);
      await b.setSpeed(2.0);
      await a.play();
      await b.play();
      int total(_Out o) => o.starts.last.$2 - o.starts.first.$2;
      expect(total(fast), lessThan(total(slow)));
    });

    test('stopping inside a pause ends the reader promptly and keeps the position', () async {
      final out = _Out();
      const long = PauseTable(headline: 1000, sentence: 1000, paragraph: 1000, placeLine: 1000);
      final r = SentenceReader(primary: out, pauseTable: long)..load(text);
      final f = r.play();
      await Future<void>.delayed(const Duration(milliseconds: 200)); // inside the pause after the headline
      final sw = Stopwatch()..start();
      await r.stop();
      await f;
      expect(sw.elapsedMilliseconds, lessThan(200));
      expect(r.state, ReaderState.idle);
      expect(r.index, 1);
    });

    test('the clock does not run while paused', () async {
      final out = _Out();
      const long = PauseTable(headline: 300, placeLine: 0, sentence: 0, paragraph: 0);
      final r = SentenceReader(primary: out, pauseTable: long)..load(text);
      final f = r.play();
      await Future<void>.delayed(const Duration(milliseconds: 100)); // headline played, now in its 300 ms pause
      await r.pause();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(out.starts.length, 1, reason: 'nothing starts while paused');
      await r.resume();
      await f;
      expect(out.starts.length, 4);
    });
  });
}
