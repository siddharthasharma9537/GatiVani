import 'pause_table.dart';

/// Splits a story's narration text (one continuous story, no page markers) into the parts to read one at a time, each with the
/// kind of break that follows it ([splitParts]); [split] gives just the texts.
///
/// Sentence boundaries: `।`, `॥`, `?`, `!`, `…`, and `.` followed by whitespace; a blank line or a line break always ends a
/// paragraph. A full stop is NOT a boundary after a known abbreviation (డా., రూ., శ్రీ., కి.మీ.) or a single capital letter
/// (initials), and never inside a number or date ("3.5", "12.11.2026": no whitespace follows the dot). Two or more dots in a row
/// ("వెళ్లి..") are a soft break inside the sentence, not a full stop. Fragments with no letter or digit are dropped; very short
/// fragments are joined to the next one; sentences longer than [maxChars] are cut at a comma, else a space.
///
/// Boundary kinds (see [Boundary]): the first paragraph is the headline ([firstParagraphIsHeadline]); a later short paragraph with
/// no closing punctuation is a subheading; a dateline ("ఈనాడు, హైదరాబాద్:") at the start of a body paragraph is its own part
/// (place line); quoted passages ('' '', “ ”, " ") are split out, with a short break before ([Boundary.toQuote]) and after
/// ([Boundary.afterQuote]) them and the quote marks themselves not spoken; the last part of a paragraph carries the paragraph
/// break, which wins over a quote or sentence break at the same spot.
class NarrationSegmenter {
  const NarrationSegmenter({this.maxChars = 220, this.minChars = 12, this.firstParagraphIsHeadline = true, this.subheadMaxChars = 90});

  final int maxChars;
  final int minChars;
  final bool firstParagraphIsHeadline;
  final int subheadMaxChars;

  static const _abbreviations = {
    'డా', 'రూ', 'శ్రీ', 'శ్రీమతి', 'సెం', 'మి', 'కి', 'మీ', 'ప్రొ', 'సం', 'తే', 'నం', 'Dr', 'Mr', 'Mrs', 'Ms', 'Rs', 'No', 'St',
  };
  static final _hasLetterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final _ws = RegExp(r'\s');
  static final _teluguInitial = RegExp('^[క-హ][ా-ౌం]?\$');
  static final _dateline = RegExp('^\\s*(?:ఈనాడు|న్యూస్‌?టుడే)\\s*[-–,]?\\s*[^:.\\n]{0,140}:\\s*');
  static final _quote = RegExp('(?:\'\'|“|")(.*?)(?:\'\'|”|"|\$)', dotAll: true);
  static final _terminal = RegExp(r'[.?!।॥…:]["”’)]*$');

  List<String> split(String text) => [for (final p in splitParts(text)) p.text];

  List<NarrationPart> splitParts(String text) {
    final parts = <NarrationPart>[];
    final paragraphs = [for (final p in text.replaceAll('\r', '').split(RegExp(r'\n+'))) p.trim()].where((p) => p.isNotEmpty).toList();
    for (var i = 0; i < paragraphs.length; i++) {
      final para = paragraphs[i];
      final before = parts.length;
      if (i == 0 && firstParagraphIsHeadline) {
        _addSentences(parts, para, Boundary.sentence);
        if (parts.length > before) parts[parts.length - 1] = NarrationPart(parts.last.text, Boundary.headline);
        continue;
      }
      if (para.length <= subheadMaxChars && !_terminal.hasMatch(para) && _hasLetterOrDigit.hasMatch(para)) {
        parts.add(NarrationPart(_softBreaks(para), Boundary.subhead));
        continue;
      }
      _addBody(parts, para);
      if (parts.length > before) parts[parts.length - 1] = NarrationPart(parts.last.text, Boundary.paragraph);
    }
    return _tidy(parts);
  }

  static String _softBreaks(String t) => t.replaceAll(RegExp(r'\.{2,}'), ', ').replaceAll(RegExp(r'\s+'), ' ').trim();

  void _addBody(List<NarrationPart> parts, String para) {
    var t = para;
    final m = _dateline.firstMatch(t);
    if (m != null) {
      parts.add(NarrationPart(_softBreaks(t.substring(0, m.end)), Boundary.placeLine));
      t = t.substring(m.end);
    }
    t = _softBreaks(t);
    var pos = 0;
    for (final q in _quote.allMatches(t)) {
      final lead = t.substring(pos, q.start);
      if (lead.trim().isNotEmpty) {
        _addSentences(parts, lead, Boundary.sentence);
        parts[parts.length - 1] = NarrationPart(parts.last.text, Boundary.toQuote);
      }
      final inner = q.group(1) ?? '';
      if (inner.trim().isNotEmpty) {
        final b = parts.length;
        _addSentences(parts, inner, Boundary.sentence);
        if (parts.length > b) parts[parts.length - 1] = NarrationPart(parts.last.text, Boundary.afterQuote);
      }
      pos = q.end;
    }
    if (t.substring(pos).trim().isNotEmpty) _addSentences(parts, t.substring(pos), Boundary.sentence);
  }

  /// Sentences of [text] (long ones cut at commas), all with [last] as their boundary except cuts, which get [Boundary.softCut].
  void _addSentences(List<NarrationPart> parts, String text, Boundary last) {
    for (final s in _splitSentences(text.trim())) {
      final pieces = _cap(s);
      for (var k = 0; k < pieces.length; k++) {
        parts.add(NarrationPart(pieces[k], k == pieces.length - 1 ? last : Boundary.softCut));
      }
    }
  }

  List<NarrationPart> _tidy(List<NarrationPart> parts) {
    final kept = parts.where((p) => _hasLetterOrDigit.hasMatch(p.text)).toList();
    // join very short fragments to the next part (a lone "ఈనాడు:" would be a choppy clip); the next part's break is kept
    final out = <NarrationPart>[];
    var carry = '';
    for (var i = 0; i < kept.length; i++) {
      final p = kept[i];
      final joined = carry.isEmpty ? p.text : '$carry ${p.text}';
      if (joined.length < minChars && i != kept.length - 1) {
        carry = joined;
      } else {
        out.add(NarrationPart(joined, p.after));
        carry = '';
      }
    }
    if (carry.isNotEmpty) out.add(NarrationPart(carry, Boundary.paragraph));
    return out;
  }

  List<String> _splitSentences(String p) {
    if (p.isEmpty) return const [];
    final out = <String>[];
    var start = 0;
    for (var i = 0; i < p.length; i++) {
      final ch = p[i];
      if (!'।॥?!….'.contains(ch)) continue;
      // swallow a run of closing punctuation/quotes: "?!" or ".”"
      var end = i + 1;
      while (end < p.length && '।॥?!….”’")'.contains(p[end])) {
        end++;
      }
      final atEnd = end >= p.length;
      if (!atEnd && !_ws.hasMatch(p[end])) continue; // "3.5", "12.11.2026", "a.b"
      if (ch == '.' && !atEnd && _isAbbreviation(p, start, i)) continue;
      out.add(p.substring(start, end).trim());
      start = end;
      i = end - 1;
    }
    if (start < p.length) out.add(p.substring(start).trim());
    return out;
  }

  bool _isAbbreviation(String p, int start, int dot) {
    var b = dot;
    while (b > start && !_ws.hasMatch(p[b - 1]) && p[b - 1] != '.') {
      b--;
    }
    final token = p.substring(b, dot);
    if (_abbreviations.contains(token)) return true;
    // an initial: one capital Latin letter
    if (token.length == 1 && RegExp(r'[A-Z]').hasMatch(token)) return true;
    // a Telugu initial: one consonant with an optional vowel sign / anusvara ("టి.", "కె.", "వై.")
    if (_teluguInitial.hasMatch(token)) return true;
    // "కి.మీ." : the piece before this dot sits after another dot
    return b > start && p[b - 1] == '.' && _abbreviations.contains(token);
  }

  List<String> _cap(String s) {
    if (s.length <= maxChars) return [s];
    final out = <String>[];
    var rest = s;
    while (rest.length > maxChars) {
      var cut = -1;
      for (final c in const [',', ';', ':', '،']) {
        cut = cut > 0 ? cut : rest.lastIndexOf(c, maxChars - 1) + 1;
      }
      if (cut <= minChars) cut = rest.lastIndexOf(' ', maxChars);
      if (cut <= 0) cut = maxChars;
      out.add(rest.substring(0, cut).trim());
      rest = rest.substring(cut).trim();
    }
    if (rest.isNotEmpty) out.add(rest);
    return out;
  }
}
