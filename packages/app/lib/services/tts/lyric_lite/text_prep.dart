import '../indic_tiny/telugu_normalizer.dart';
import 'tokenizer.dart';

/// Text handling for Lyric Lite, as its own `inference.py` does it: normalise, drop what the tokenizer cannot read, and cut into
/// pieces of at most [maxTokens] tokens (sentence ends, then commas) so each piece is spoken in one go.
class LyricTextPrep {
  LyricTextPrep(this.tokenizer, {this.maxTokens = 50});

  final LyricTokenizer tokenizer;
  final int maxTokens;

  static const _teluguNormalizer = TeluguNormalizer();
  static final _invisible = RegExp('[​‌‍﻿­]');
  static final _spaces = RegExp('[   -   　\t\r\n\f\v]');
  static final _sentenceEnd = RegExp(r'(?<=[।.?!])\s+');
  static final _comma = RegExp(r'(?<=,)\s+');
  static final _manySpaces = RegExp(r' {2,}');

  /// Numbers to words, curly quotes straightened, invisible characters removed, unreadable characters (Latin letters, emoji, ...)
  /// dropped. Returns text the tokenizer reads without `<unk>`.
  String normalize(String text) {
    var t = _teluguNormalizer
        .normalize(text)
        .replaceAll('’', "'")
        .replaceAll('‘', "'");
    t = t.replaceAll(_invisible, '').replaceAll(_spaces, ' ');
    final b = StringBuffer();
    for (final rune in t.runes) {
      final ch = String.fromCharCode(rune);
      b.write(tokenizer.knows(ch) ? ch : ' ');
    }
    return b.toString().replaceAll(_manySpaces, ' ').trim();
  }

  /// Pieces the model can read in one go. A sentence over [maxTokens] tokens is split at commas and the parts regrouped up to
  /// [maxTokens]; a part still over [hardLimit] tokens is cut at spaces (the model's attention window is finite).
  List<String> split(String text, {int hardLimit = 150}) {
    int n(String s) => tokenizer.encode(s).length;

    List<String> group(List<String> parts) {
      final out = <String>[];
      for (final p in parts) {
        if (out.isNotEmpty && n('${out.last} $p') <= maxTokens) {
          out[out.length - 1] = '${out.last} $p';
        } else {
          out.add(p);
        }
      }
      return out;
    }

    final pieces = <String>[];
    for (final sentence in text
        .split(_sentenceEnd)
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)) {
      if (n(sentence) <= maxTokens) {
        pieces.add(sentence);
        continue;
      }
      final parts = group(sentence
          .split(_comma)
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList());
      for (final part in parts) {
        pieces.addAll(n(part) <= hardLimit ? [part] : group(part.split(' ')));
      }
    }
    return pieces;
  }

  static final _alnum = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// Last touches before a piece is spoken: a full stop after a letter or digit (the model ends sentences on one), and the number
  /// of frames to run on after it says "end" (3 for a short piece, otherwise 1, plus 2).
  ({String text, int framesAfterEos}) prepare(String piece) {
    var t = piece
        .trim()
        .replaceAll('\n', ' ')
        .replaceAll('\r', ' ')
        .replaceAll('  ', ' ');
    final words = t.split(' ').where((w) => w.isNotEmpty).length;
    final guess = words <= 4 ? 3 : 1;
    if (t.isNotEmpty && _alnum.hasMatch(t[t.length - 1])) t = '$t.';
    return (text: t, framesAfterEos: guess + 2);
  }
}
