import 'dart:typed_data';

/// A tensor that lives in the runtime (on the native side), not in Dart. Lyric Lite passes about 50 MB of attention cache from one
/// step to the next, so the cache must never be copied into Dart lists: values are handed from one `run` to the next as they are.
abstract class LyricValue {}

/// Runs the four graphs of Lyric Lite (`text_conditioner`, `flow_lm_main_int8`, `flow_lm_flow_int8`, `mimi_decoder_int8`). The engine
/// only talks to this interface, so it is tested without a runtime.
abstract class LyricRunner {
  Future<void> load();

  Future<LyricValue> f32(List<int> shape, Float32List data);
  Future<LyricValue> i64(List<int> shape, List<int> data);
  Future<LyricValue> boolean(List<int> shape, List<bool> data);

  /// Run [graph]; outputs come back in the graph's output order.
  Future<List<LyricValue>> run(String graph, Map<String, LyricValue> inputs);

  /// Copy a (small) float tensor into Dart.
  Future<Float32List> read(LyricValue v);

  /// Free a value's native memory.
  Future<void> release(LyricValue v);

  Future<void> dispose();
}
