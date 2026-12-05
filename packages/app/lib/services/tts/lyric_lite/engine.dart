import 'dart:math' as math;
import 'dart:typed_data';

import '../tts_engine.dart';
import 'config.dart';
import 'runner.dart';
import 'text_prep.dart';
import 'tokenizer.dart';

/// Lyric Lite Telugu (10X Technologies; Kyutai Pocket TTS family) running on the device through a [LyricRunner]. Per piece of text:
/// the text becomes embeddings, then a transformer produces one 32-number latent per 80 ms frame (a small flow network turns the
/// transformer's output and a draw of noise into that latent), until the model says "end"; the Mimi decoder turns the latents into
/// 24 kHz audio. The transformer's attention cache and the decoder's convolution tails are carried from step to step inside the
/// runtime. Same procedure as the model's reference ONNX runner (`pocket_tts_onnx.py`), temperature 0.3, one flow step.
class LyricLiteEngine implements TtsEngine {
  LyricLiteEngine(
      {required this.config,
      required this.tokenizer,
      required this.runner,
      this.seed});

  final LyricConfig config;
  final LyricTokenizer tokenizer;
  final LyricRunner runner;
  final int?
      seed; // fixed noise for repeatable audio (tests); null = new noise each time
  late final LyricTextPrep prep =
      LyricTextPrep(tokenizer, maxTokens: config.maxTokenPerChunk);

  static const textGraph = 'text_conditioner';
  static const mainGraph = 'flow_lm_main_int8';
  static const flowGraph = 'flow_lm_flow_int8';
  static const decoderGraph = 'mimi_decoder_int8';
  static const _silenceSeconds = 0.3; // returned for text with nothing readable
  static const _decodeChunk = 12; // frames per decoder call
  static const _eosThreshold = -4.0;
  static const _flowOffset =
      2; // main graph outputs: conditioning, eos_logit, then the state
  static const _mimiOffset = 1; // decoder outputs: audio, then the state

  bool _loaded = false;
  late final math.Random _rng = math.Random(seed);
  final Map<String, Map<String, LyricValue>> _voiceStates = {};
  Map<String, LyricValue>? _emptyFlowState;
  Map<String, LyricValue>? _mimiStart;
  LyricValue? _emptySeq, _emptyText, _s, _t;

  @override
  String get id => 'lyric-lite-te';

  @override
  List<String> get voices => config.voices.keys.toList();

  @override
  Future<void> init() async {
    if (_loaded) return;
    await runner.load();
    _emptySeq = await runner.f32([1, 0, config.latentDim], Float32List(0));
    _emptyText =
        await runner.f32([1, 0, config.conditioningDim], Float32List(0));
    _s = await runner.f32([1, 1], Float32List.fromList([0]));
    _t = await runner.f32([1, 1], Float32List.fromList([1]));
    _emptyFlowState = await _freshState(config.flowState);
    _mimiStart = await _freshState(config.mimiState);
    _loaded = true;
  }

  @override
  Future<void> dispose() async {
    final all = <LyricValue>[
      for (final v in [_emptySeq, _emptyText, _s, _t])
        if (v != null) v,
      ...?_emptyFlowState?.values,
      ...?_mimiStart?.values,
      for (final s in _voiceStates.values) ...s.values,
    ];
    _voiceStates.clear();
    _emptyFlowState = _mimiStart = null;
    _emptySeq = _emptyText = _s = _t = null;
    _loaded = false;
    for (final v in all) {
      await runner.release(v);
    }
    await runner.dispose();
  }

  @override
  Future<TtsAudio> synthesize(String text,
      {String? voice, double speed = 1.0}) async {
    await init();
    final name = (voice != null && config.voices.containsKey(voice))
        ? voice
        : config.voices.keys.first;
    final base = _voiceStates[name] ??= await _condition(config.voices[name]!);
    final audio = <Float32List>[];
    var total = 0;
    for (final piece in prep.split(prep.normalize(text))) {
      final p = prep.prepare(piece);
      final ids = tokenizer.encode(p.text);
      if (ids.isEmpty) continue;
      final latents = await _generate(base, ids, p.framesAfterEos);
      if (latents.isEmpty) continue;
      final pcm = await _decode(latents);
      audio.add(pcm);
      total += pcm.length;
    }
    // A sentence with nothing the model can read (an English headline, a bare number, punctuation) gives no audio at all. iOS's player
    // refuses a WAV with no samples ("Cannot Open", -11828), which sent the whole story to the phone voice: give it a short silence.
    if (total == 0) return TtsAudio(Float32List((_silenceSeconds * config.sampleRate).round()), config.sampleRate);
    final out = Float32List(total);
    var at = 0;
    for (final a in audio) {
      out.setRange(at, at + a.length, a);
      at += a.length;
    }
    return TtsAudio(out, config.sampleRate);
  }

  // ------------------------------------------------------------------ state
  Future<Map<String, LyricValue>> _freshState(List<StateSlot> slots) async {
    final state = <String, LyricValue>{};
    for (final s in slots) {
      state[s.inputName] = switch (s.dtype) {
        'float32' => await runner.f32(
            s.shape,
            Float32List(s.elements)
              ..fillRange(
                  0,
                  s.elements,
                  s.fill == 'nan'
                      ? double.nan
                      : (s.fill == 'ones' ? 1.0 : 0.0))),
        'int64' => await runner.i64(
            s.shape, List<int>.filled(s.elements, s.fill == 'ones' ? 1 : 0)),
        'bool' => await runner.boolean(
            s.shape, List<bool>.filled(s.elements, s.fill == 'ones')),
        _ => throw StateError('Unsupported state type ${s.dtype}'),
      };
    }
    return state;
  }

  /// The state values of a run's outputs (output [offset] + slot position), keyed by the next run's input names.
  Map<String, LyricValue> _stateFrom(
          List<LyricValue> outs, List<StateSlot> slots, int offset) =>
      {
        for (var i = 0; i < slots.length; i++)
          slots[i].inputName: outs[offset + i]
      };

  Future<void> _releaseAll(Iterable<LyricValue> values) async {
    for (final v in values) {
      await runner.release(v);
    }
  }

  /// Feed the voice sample through the transformer once; the resulting attention cache is the starting point of every piece.
  Future<Map<String, LyricValue>> _condition(LyricVoice voice) async {
    final emb = await runner
        .f32([1, voice.frames, config.conditioningDim], voice.embeddings);
    final outs = await runner.run(mainGraph,
        {'sequence': _emptySeq!, 'text_embeddings': emb, ..._emptyFlowState!});
    await _releaseAll([emb, outs[0], outs[1]]);
    return _stateFrom(outs, config.flowState, _flowOffset);
  }

  // ------------------------------------------------------------------ generation
  Future<List<Float32List>> _generate(
      Map<String, LyricValue> base, List<int> ids, int framesAfterEos) async {
    final tokens = await runner.i64([1, ids.length], ids);
    final emb = (await runner.run(textGraph, {'token_ids': tokens})).first;
    await runner.release(tokens);

    var outs = await runner.run(
        mainGraph, {'sequence': _emptySeq!, 'text_embeddings': emb, ...base});
    await _releaseAll([emb, outs[0], outs[1]]);
    var state = _stateFrom(outs, config.flowState, _flowOffset);
    var owned = true; // `base` is shared across pieces: never freed here

    var curr = await runner.f32(
        [1, 1, config.latentDim],
        Float32List(config.latentDim)
          ..fillRange(0, config.latentDim, double.nan));
    final frameLimit = ((ids.length / 3.0 + 2.0) * config.frameRate).ceil();
    final std = math.sqrt(config.temperature);
    final latents = <Float32List>[];
    int? eosStep;
    for (var step = 0; step < frameLimit; step++) {
      outs = await runner.run(mainGraph,
          {'sequence': curr, 'text_embeddings': _emptyText!, ...state});
      await runner.release(curr);
      final cond = outs[0];
      final eos = (await runner.read(outs[1]))[0];
      await runner.release(outs[1]);
      if (owned) await _releaseAll(state.values);
      state = _stateFrom(outs, config.flowState, _flowOffset);
      owned = true;

      if (eos > _eosThreshold && eosStep == null) eosStep = step;
      if (eosStep != null && step >= eosStep + framesAfterEos) {
        await runner.release(cond);
        curr = await runner.f32([1, 1, config.latentDim],
            Float32List(config.latentDim)); // placeholder, freed below
        break;
      }

      final x = Float32List(config.latentDim);
      if (config.temperature > 0) {
        for (var i = 0; i < x.length; i++) {
          x[i] = (_gauss() * std);
        }
      }
      final xv = await runner.f32([1, config.latentDim], x);
      final flow =
          await runner.run(flowGraph, {'c': cond, 's': _s!, 't': _t!, 'x': xv});
      final f = await runner.read(flow[0]);
      await _releaseAll([flow[0], xv, cond]);
      final latent = Float32List(config.latentDim);
      for (var i = 0; i < latent.length; i++) {
        latent[i] = x[i] + f[i]; // one flow step: dt = 1
      }
      latents.add(latent);
      curr = await runner.f32([1, 1, config.latentDim], latent);
    }
    await runner.release(curr);
    if (owned) await _releaseAll(state.values);
    return latents;
  }

  double _gauss() {
    final u1 = 1.0 - _rng.nextDouble();
    final u2 = _rng.nextDouble();
    return math.sqrt(-2.0 * math.log(u1)) * math.cos(2.0 * math.pi * u2);
  }

  // ------------------------------------------------------------------ decoding
  Future<Float32List> _decode(List<Float32List> latents) async {
    var state = _mimiStart!;
    var owned = false; // the start state is shared
    final chunks = <Float32List>[];
    var total = 0;
    for (var i = 0; i < latents.length; i += _decodeChunk) {
      final n = math.min(_decodeChunk, latents.length - i);
      final flat = Float32List(n * config.latentDim);
      for (var k = 0; k < n; k++) {
        flat.setRange(
            k * config.latentDim, (k + 1) * config.latentDim, latents[i + k]);
      }
      final lv = await runner.f32([1, n, config.latentDim], flat);
      final outs = await runner.run(decoderGraph, {'latent': lv, ...state});
      await runner.release(lv);
      final pcm = await runner.read(outs[0]);
      await runner.release(outs[0]);
      if (owned) await _releaseAll(state.values);
      state = _stateFrom(outs, config.mimiState, _mimiOffset);
      owned = true;
      chunks.add(pcm);
      total += pcm.length;
    }
    if (owned) await _releaseAll(state.values);
    final out = Float32List(total);
    var at = 0;
    for (final c in chunks) {
      out.setRange(at, at + c.length, c);
      at += c.length;
    }
    return out;
  }
}
