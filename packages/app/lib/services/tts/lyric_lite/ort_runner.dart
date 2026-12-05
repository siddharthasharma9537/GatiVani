import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import '../indic_tiny/ort_loader.dart';
import 'runner.dart';

class _Ort implements LyricValue {
  _Ort(this.value);
  final OrtValue value;
}

/// [LyricRunner] on `flutter_onnxruntime` (ONNX Runtime Mobile). Values stay native between steps; only [read] copies, and only the
/// few numbers the engine needs (the end-of-speech logit, a 32-number latent, a chunk of audio).
class OrtLyricRunner implements LyricRunner {
  OrtLyricRunner(this.locations, {this.threads = 4});

  /// Graph name -> file path.
  final Map<String, String> locations;
  final int threads;
  final Map<String, OrtSession> _sessions = {};
  final OnnxRuntime _ort = OnnxRuntime();

  @override
  Future<void> load() async {
    await ensureOrtLoaded();
    for (final e in locations.entries) {
      _sessions[e.key] ??= await _ort.createSession(
        e.value,
        options: OrtSessionOptions(intraOpNumThreads: threads, interOpNumThreads: 1, providers: [OrtProvider.CPU]),
      );
    }
  }

  @override
  Future<LyricValue> f32(List<int> shape, Float32List data) async => _Ort(await OrtValue.fromList(data, shape));

  @override
  Future<LyricValue> i64(List<int> shape, List<int> data) async =>
      _Ort(await OrtValue.fromList(Int64List.fromList(data), shape));

  @override
  Future<LyricValue> boolean(List<int> shape, List<bool> data) async => _Ort(await OrtValue.fromList(data, shape));

  @override
  Future<List<LyricValue>> run(String graph, Map<String, LyricValue> inputs) async {
    final session = _sessions[graph] ?? (throw StateError('Graph $graph is not loaded'));
    final outs = await session.run({for (final e in inputs.entries) e.key: (e.value as _Ort).value});
    return [for (final name in session.outputNames) _Ort(outs[name]!)];
  }

  @override
  Future<Float32List> read(LyricValue v) async {
    final flat = await (v as _Ort).value.asFlattenedList();
    return Float32List.fromList([for (final x in flat) (x as num).toDouble()]);
  }

  @override
  Future<void> release(LyricValue v) => (v as _Ort).value.dispose();

  @override
  Future<void> dispose() async {
    for (final s in _sessions.values) {
      await s.close();
    }
    _sessions.clear();
  }
}
