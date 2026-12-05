import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gativani_app/services/tts/lyric_lite/config.dart';
import 'package:gativani_app/services/tts/lyric_lite/engine.dart';
import 'package:gativani_app/services/tts/lyric_lite/runner.dart';
import 'package:gativani_app/services/tts/lyric_lite/text_prep.dart';
import 'package:gativani_app/services/tts/lyric_lite/tokenizer.dart';

class _V implements LyricValue {
  _V(this.shape, this.data);
  final List<int> shape;
  final List<num> data;
  bool freed = false;
}

/// Stands in for ONNX Runtime: the main graph says "end" at its [eosAt]-th step, the decoder returns 1920 samples per frame.
class _FakeRunner implements LyricRunner {
  _FakeRunner({this.eosAt = 6});
  final int eosAt;
  final List<_V> all = [];
  int mainSteps = 0;
  int flowCalls = 0;
  final List<int> decodeFrames = [];
  bool disposed = false;

  _V _mk(List<int> shape, List<num> data) {
    final v = _V(shape, data);
    all.add(v);
    return v;
  }

  @override
  Future<void> load() async {}
  @override
  Future<LyricValue> f32(List<int> shape, Float32List data) async => _mk(shape, data);
  @override
  Future<LyricValue> i64(List<int> shape, List<int> data) async => _mk(shape, data);
  @override
  Future<LyricValue> boolean(List<int> shape, List<bool> data) async => _mk(shape, data.map((b) => b ? 1 : 0).toList());

  @override
  Future<List<LyricValue>> run(String graph, Map<String, LyricValue> inputs) async {
    for (final v in inputs.values) {
      expect((v as _V).freed, isFalse, reason: 'an input to $graph was already released');
    }
    switch (graph) {
      case LyricLiteEngine.textGraph:
        final n = (inputs['token_ids'] as _V).shape[1];
        return [_mk([1, n, 1024], List.filled(n * 1024, 0.5))];
      case LyricLiteEngine.mainGraph:
        final isStep = (inputs['sequence'] as _V).shape[1] == 1;
        if (isStep) mainSteps++;
        // state_0 is a counter; pass it on incremented
        final counter = (inputs['state_0'] as _V).data[0] + 1;
        return [
          _mk([1, 1024], List.filled(1024, 0.0)),
          _mk([1, 1], [isStep && mainSteps > eosAt ? 1.0 : -10.0]),
          _mk([1], [counter]),
          _mk([1], [0]),
        ];
      case LyricLiteEngine.flowGraph:
        flowCalls++;
        return [_mk([1, 32], List.filled(32, 0.25))];
      case LyricLiteEngine.decoderGraph:
        final n = (inputs['latent'] as _V).shape[1];
        decodeFrames.add(n);
        return [_mk([1, 1, n * 1920], List.filled(n * 1920, 0.1)), _mk([1], [1])];
    }
    throw StateError('unexpected graph $graph');
  }

  @override
  Future<Float32List> read(LyricValue v) async => Float32List.fromList((v as _V).data.map((e) => e.toDouble()).toList());
  @override
  Future<void> release(LyricValue v) async {
    final x = v as _V;
    expect(x.freed, isFalse, reason: 'double release');
    x.freed = true;
  }

  @override
  Future<void> dispose() async => disposed = true;

  int get live => all.where((v) => !v.freed).length;
}

LyricConfig _config() => LyricConfig.fromJson(jsonEncode({
      'latent_dim': 32,
      'conditioning_dim': 1024,
      'sample_rate': 24000,
      'frame_rate': 12.5,
      'max_token_per_chunk': 50,
      'default_temperature': 0.3,
      'flow_lm_state_manifest': [
        {'input_name': 'state_0', 'dtype': 'int64', 'fill': 'zeros', 'shape': [1], 'index': 0},
        {'input_name': 'state_1', 'dtype': 'int64', 'fill': 'zeros', 'shape': [1], 'index': 1},
      ],
      'mimi_state_manifest': [
        {'input_name': 'state_0', 'dtype': 'bool', 'fill': 'ones', 'shape': [1], 'index': 0},
      ],
      'voices': {
        'ahana': {'frames': 2, 'f32_base64': base64Encode(Float32List(2 * 1024).buffer.asUint8List())},
      },
    }));

void main() {
  final tokenizer = LyricTokenizer.fromJson(File('test/fixtures/lyric_tokenizer.json').readAsStringSync());

  final golden = (jsonDecode(File('test/fixtures/lyric_golden.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();

  group('tokenizer (same ids as sentencepiece)', () {
    for (final g in golden) {
      test(g['text'] as String, () => expect(tokenizer.encode(g['text'] as String), (g['ids'] as List).cast<int>()));
    }
    test('knows Telugu letters, not Latin ones', () {
      expect(tokenizer.knows('మ'), isTrue);
      expect(tokenizer.knows('a'), isFalse);
    });
  });

  group('text prep', () {
    final prep = LyricTextPrep(tokenizer);
    for (final g in golden) {
      final text = g['text'] as String;
      if (RegExp('[A-Za-z]').hasMatch(text)) continue;
      test('split like inference.py: $text', () => expect(prep.split(prep.normalize(text)), (g['split'] as List).cast<String>()));
    }
    test('Latin letters are dropped', () => expect(prep.normalize('ab ముఖ్యమంత్రి xyz'), 'ముఖ్యమంత్రి'));
    test('a full stop follows a letter, not a sign or a stop', () {
      expect(prep.prepare('హల').text, 'హల.');
      expect(prep.prepare('హలో').text, 'హలో'); // ends in a vowel sign: not a letter, so Python's isalnum() says no too
      expect(prep.prepare('వచ్చారు.').text, 'వచ్చారు.');
      expect(prep.prepare('హలో').framesAfterEos, 5);
      expect(prep.prepare('ఇది ఒక పరీక్ష మరియు మరొకటి').framesAfterEos, 3);
    });
  });

  group('engine', () {
    test('runs until the model says end, decodes every frame and frees everything it made', () async {
      final r = _FakeRunner(eosAt: 6);
      final e = LyricLiteEngine(config: _config(), tokenizer: tokenizer, runner: r, seed: 1);
      final audio = await e.synthesize('ముఖ్యమంత్రి ఈరోజు సచివాలయంలో సమావేశమయ్యారు.');
      // 4 words -> 5 frames after the end flag. End flagged on step 6 (0-based), the loop stops at step 11;
      // frames are produced for steps 0..10 -> 11 latents, decoded as 11 frames.
      expect(r.flowCalls, 11);
      expect(r.decodeFrames, [11]);
      expect(audio.samples.length, 11 * 1920);
      expect(audio.sampleRate, 24000);
      await e.dispose();
      expect(r.live, 0, reason: 'every value must be released');
      expect(r.disposed, isTrue);
    });

    test('long text is spoken piece by piece; decoder chunks are at most 12 frames', () async {
      final r = _FakeRunner(eosAt: 20);
      final e = LyricLiteEngine(config: _config(), tokenizer: tokenizer, runner: r, seed: 1);
      final audio = await e.synthesize('మొదటి వాక్యం ఇది. రెండవ వాక్యం అది.');
      expect(r.decodeFrames.every((n) => n <= 12), isTrue);
      expect(audio.samples.length, r.decodeFrames.fold<int>(0, (a, n) => a + n) * 1920);
      await e.dispose();
      expect(r.live, 0);
    });

    test('text with nothing readable gives a short silence, never an empty WAV (iOS cannot open one)', () async {
      final r = _FakeRunner();
      final e = LyricLiteEngine(config: _config(), tokenizer: tokenizer, runner: r);
      final audio = await e.synthesize('abc xyz');
      expect(audio.samples.length, 7200); // 0.3 s at 24 kHz
      expect(audio.samples.every((x) => x == 0), isTrue);
      expect(audio.toWav().length, greaterThan(44));
      await e.dispose();
    });
  });
}
