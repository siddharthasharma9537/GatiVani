import 'dart:convert';

/// The SentencePiece unigram tokenizer of Lyric Lite (4,000 pieces, identity normaliser, no byte fallback), read from the pack's
/// `tokenizer.json` (`{"pieces": [[piece, score, type], ...], "unk_id": 0}`). Same result as `sentencepiece` for this model:
/// a dummy prefix `▁`, spaces written as `▁`, then the highest-scoring split (Viterbi); a character with no piece becomes `<unk>`.
class LyricTokenizer {
  LyricTokenizer._(this._ids, this._scores, this.unkId, this._maxLen,
      this._unkScore, this._singles);

  factory LyricTokenizer.fromJson(String json) {
    final m = jsonDecode(json) as Map<String, dynamic>;
    final pieces = (m['pieces'] as List).cast<List>();
    final ids = <String, int>{};
    final scores = <String, double>{};
    final singles = <int>{};
    var minScore = 0.0;
    var maxLen = 1;
    for (var i = 0; i < pieces.length; i++) {
      final piece = pieces[i][0] as String;
      final score = (pieces[i][1] as num).toDouble();
      final type = pieces[i][2] as int;
      if (type != 1) {
        continue; // normal pieces only (not unk / control / unused)
      }
      ids[piece] = i;
      scores[piece] = score;
      if (score < minScore) minScore = score;
      final len = piece.runes.length;
      if (len > maxLen) maxLen = len;
      if (len == 1) singles.add(piece.runes.first);
    }
    return LyricTokenizer._(ids, scores, m['unk_id'] as int? ?? 0, maxLen,
        minScore - 10.0, singles);
  }

  final Map<String, int> _ids;
  final Map<String, double> _scores;
  final int unkId;
  final int _maxLen;
  final double _unkScore; // SentencePiece: smallest piece score minus 10
  final Set<int> _singles; // characters that are a piece by themselves

  /// True when [ch] (one character) is something the model can read: it is a piece, or the word-boundary mark.
  bool knows(String ch) {
    final r = ch.runes;
    return r.length == 1 && (_singles.contains(r.first) || ch == ' ');
  }

  /// Token ids of [text] (no BOS/EOS), as `SentencePieceProcessor.encode` would give.
  List<int> encode(String text) {
    if (text.isEmpty) return const [];
    final chars =
        '▁${text.replaceAll(' ', '▁')}'.runes.map(String.fromCharCode).toList();
    final n = chars.length;
    final best = List<double>.filled(n + 1, double.negativeInfinity)..[0] = 0;
    final from =
        List<int>.filled(n + 1, -1); // start of the piece that ends here
    final isUnk = List<bool>.filled(n + 1, false);
    for (var i = 0; i < n; i++) {
      if (best[i] == double.negativeInfinity) continue;
      var hasSingle = false;
      final sb = StringBuffer();
      for (var len = 1; len <= _maxLen && i + len <= n; len++) {
        sb.write(chars[i + len - 1]);
        final piece = sb.toString();
        final s = _scores[piece];
        if (s == null) continue;
        if (len == 1) hasSingle = true;
        final cand = best[i] + s;
        if (cand > best[i + len]) {
          best[i + len] = cand;
          from[i + len] = i;
          isUnk[i + len] = false;
        }
      }
      if (!hasSingle) {
        final cand = best[i] + _unkScore;
        if (cand > best[i + 1]) {
          best[i + 1] = cand;
          from[i + 1] = i;
          isUnk[i + 1] = true;
        }
      }
    }
    final out = <int>[];
    var lastWasUnk = false;
    for (var end = n; end > 0;) {
      final start = from[end];
      if (isUnk[end]) {
        if (!lastWasUnk) out.add(unkId); // SentencePiece folds a run of unknown characters into one <unk>
        lastWasUnk = true;
      } else {
        out.add(_ids[chars.sublist(start, end).join()]!);
        lastWasUnk = false;
      }
      end = start;
    }
    return out.reversed.toList();
  }
}
