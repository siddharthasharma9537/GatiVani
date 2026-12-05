# Lyric Lite Telugu voice pack

The high-quality on-device voice (Settings → Voice → On-device model → High quality). The app downloads the pack
`VoicePackManifest.lyricLiteTelugu` (about 126 MB, every file pinned by size and SHA-256) from the GitHub release
`voice-pack-lyric-lite-te-v1`. Model: `10X-Technologies/lyric-lite-tts-te` (Lyric Community License; credit line
"Powered by Lyric by 10X Technologies" is in the voice credits). The converted files are a Derivative under that licence:
keep `LICENSE` and `NOTICE` in the pack.

## Files in the pack
`text_conditioner.onnx`, `flow_lm_main_int8.onnx`, `flow_lm_flow_int8.onnx`, `mimi_decoder_int8.onnx`, `tokenizer.json`,
`bundle.json` (state tensors of the two stateful graphs, sizes, and the Ahana voice embedding as base64 float32),
`LICENSE`, `NOTICE`. No `mimi_encoder`: the voice embedding is computed once at build time.

## How it was built (Mac, Python 3.12)
1. Weights: `model.safetensors`, `config.yaml`, `tokenizer.model`, `voices/ahana.wav` from the Hugging Face repo above.
2. Exporter: the community Pocket TTS ONNX exporter (alfredomariamilano/pocket-tts-onnx-export, with its vendored pocket-tts).
   Changes made for Lyric: config file with `default_temperature` and `replace_characters` removed (the vendored pocket-tts
   rejects them; the app sets temperature 0.3 and straightens curly quotes itself); `MAX_COLS` and `STATIC_SEQ_LEN` in
   `scripts/export_flow_lm.py` lowered from 4096 to 1024 (state 201 MB -> 50 MB, about 2x faster).
3. `scripts.export_mimi_and_conditioner`, `scripts.export_flow_lm`, then `scripts.quantize` (int8).
4. Voice: run `mimi_encoder` on `ahana.wav`, prepend `bos_before_voice`, store as float32 (50 x 1024) in `bundle.json`.
5. Tokenizer: SentencePiece model -> `tokenizer.json` (`[piece, score, type]` list). Unigram, identity normaliser.

Measured on an Apple-silicon Mac CPU with ONNX Runtime: int8, 1024-slot cache, about 0.17 s of compute per second of audio.
Phones are slower; not yet measured there.
