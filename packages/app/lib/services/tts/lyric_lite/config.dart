import 'dart:convert';
import 'dart:typed_data';

/// One tensor the graph carries from step to step (the attention cache, a position counter, a convolution tail).
class StateSlot {
  StateSlot(
      {required this.inputName,
      required this.dtype,
      required this.fill,
      required this.shape});

  factory StateSlot.fromJson(Map<String, dynamic> j) => StateSlot(
        inputName: j['input_name'] as String,
        dtype: j['dtype'] as String,
        fill: j['fill'] as String,
        shape: (j['shape'] as List).cast<int>(),
      );

  final String inputName;
  final String dtype; // float32 | int64 | bool
  final String fill; // nan | zeros | ones
  final List<int> shape;

  int get elements => shape.fold(1, (a, b) => a * b);
}

/// `bundle.json` of the Lyric Lite pack: sizes, the state tensors of the two stateful graphs, and the voice embedding.
class LyricConfig {
  LyricConfig({
    required this.latentDim,
    required this.conditioningDim,
    required this.sampleRate,
    required this.frameRate,
    required this.maxTokenPerChunk,
    required this.temperature,
    required this.flowState,
    required this.mimiState,
    required this.voices,
  });

  factory LyricConfig.fromJson(String json) {
    final m = jsonDecode(json) as Map<String, dynamic>;
    final voices = <String, LyricVoice>{};
    (m['voices'] as Map<String, dynamic>).forEach((name, v) {
      final bytes = base64Decode(v['f32_base64'] as String);
      final data = Float32List.view(Uint8List.fromList(bytes).buffer);
      voices[name] = LyricVoice(frames: v['frames'] as int, embeddings: data);
    });
    return LyricConfig(
      latentDim: m['latent_dim'] as int,
      conditioningDim: m['conditioning_dim'] as int,
      sampleRate: m['sample_rate'] as int,
      frameRate: (m['frame_rate'] as num).toDouble(),
      maxTokenPerChunk: m['max_token_per_chunk'] as int,
      temperature: (m['default_temperature'] as num).toDouble(),
      flowState: (m['flow_lm_state_manifest'] as List)
          .map((e) => StateSlot.fromJson(e as Map<String, dynamic>))
          .toList(),
      mimiState: (m['mimi_state_manifest'] as List)
          .map((e) => StateSlot.fromJson(e as Map<String, dynamic>))
          .toList(),
      voices: voices,
    );
  }

  final int latentDim;
  final int conditioningDim;
  final int sampleRate;
  final double frameRate;
  final int maxTokenPerChunk;
  final double temperature;
  final List<StateSlot> flowState;
  final List<StateSlot> mimiState;
  final Map<String, LyricVoice> voices;
}

/// A voice: the embedding of a short voice sample (with the model's start vector in front), `frames x conditioningDim` floats.
class LyricVoice {
  LyricVoice({required this.frames, required this.embeddings});
  final int frames;
  final Float32List embeddings;
}
