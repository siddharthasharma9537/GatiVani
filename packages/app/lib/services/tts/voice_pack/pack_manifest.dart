/// One file of the voice pack: where it lives in the pinned Hugging Face revision, how big it is, and its SHA-256.
class PackFile {
  const PackFile(this.name, this.path, this.bytes, this.sha256);

  /// Name on disk inside the pack folder.
  final String name;

  /// Path inside the Hugging Face repository.
  final String path;
  final int bytes;
  final String sha256;
}

/// The voice pack the app downloads after install: Indic Tiny TTS Telugu (female + male), three ONNX graphs and the config.
///
/// Everything is pinned: the Hugging Face commit, every file's size and SHA-256. A file that does not match is deleted and
/// the install fails; nothing unverified is ever loaded.
class VoicePackManifest {
  const VoicePackManifest({
    required this.id,
    required this.version,
    required this.repo,
    required this.revision,
    required this.files,
    this.baseUrl,
    this.graphs = const ['text_encoder', 'flow_decoder', 'vocoder'],
  });

  final String id;

  /// Folder name under the pack id; bump together with [revision] so an old pack is kept until the new one is verified.
  final String version;
  final String repo;
  final String revision;
  final List<PackFile> files;

  /// Where the files are served from when not Hugging Face: `<baseUrl>/<file path>`.
  final String? baseUrl;

  /// ONNX graph names (file names without `.onnx`) the engine opens.
  final List<String> graphs;

  int get totalBytes => files.fold(0, (a, f) => a + f.bytes);

  Uri urlFor(PackFile f) =>
      Uri.parse(baseUrl != null ? '$baseUrl/${f.path}' : 'https://huggingface.co/$repo/resolve/$revision/${f.path}');

  PackFile file(String name) => files.firstWhere((f) => f.name == name);

  /// Indic Tiny TTS Telugu, Hugging Face commit 55cfc683… (2026-11-04). Hashes were measured on the downloaded files.
  static const indicTinyTelugu = VoicePackManifest(
    id: 'indic-tiny-te',
    version: '1-55cfc683',
    repo: 'sulabhkatiyar/indic-tiny-tts-telugu',
    revision: '55cfc683fafb55326a0a01932a3b2bb4374c4fc0',
    files: [
      PackFile('config.json', 'config.json', 3067, 'f745efbe7681ead8abed6be5b6ca4dc21762c870fa37810c0a06ed61bbb507f4'),
      PackFile('onnx_manifest.json', 'onnx/onnx_manifest.json', 3114,
          '9279ccdf26a12edbd138388b2ccf5f61237dee1063ed9eff885c76053efd61a6'),
      PackFile('LICENSE.md', 'LICENSE.md', 3333, '2e840a66bc2671deac72f5aff077e2385390ea2ef6de704c26aa0389372ee380'),
      PackFile('text_encoder.onnx', 'onnx/text_encoder.onnx', 17692254,
          '728d9c2529e00d30de480c598369fad24919f83cd0ac44994a64724bbd3e3839'),
      PackFile('flow_decoder.onnx', 'onnx/flow_decoder.onnx', 19169253,
          'a523c39fe6b5df3a8cc76953fce9572ea6b7d3b8677d9232a4d5968fec75c40d'),
      PackFile('vocoder.onnx', 'onnx/vocoder.onnx', 54150036,
          '44d36238a761750447038895ab194e2378f6f4ba2c2d089a4766fa52810ef353'),
    ],
  );

  /// Lyric Lite Telugu (10X Technologies), converted to ONNX int8 by GatiVani. The files are served from a GitHub release of the
  /// project repository; every file's size and SHA-256 is pinned, so nothing unverified is loaded.
  static const lyricLiteTelugu = VoicePackManifest(
    id: 'lyric-lite-te',
    version: '1-int8',
    repo: 'siddharthasharma9537/GatiVani',
    revision: 'voice-pack-lyric-lite-te-v1',
    baseUrl:
        'https://github.com/siddharthasharma9537/GatiVani/releases/download/voice-pack-lyric-lite-te-v1',
    graphs: [
      'text_conditioner',
      'flow_lm_main_int8',
      'flow_lm_flow_int8',
      'mimi_decoder_int8'
    ],
    files: [
      PackFile('LICENSE', 'LICENSE', 14928,
          '654f64cfa6eb7aafd50dcfb74a2fcae7a17c9cc18342240610c587ff8d61556a'),
      PackFile('NOTICE', 'NOTICE', 1889,
          '8c696a36be1f771da0e8c1a6be2f6ce332dfe82022054b1f534acde6e89f157d'),
      PackFile('bundle.json', 'bundle.json', 287845,
          'b49fad843e338dd73cc94b66cc16a3eac36af4706c4032be440a35a8b97b3e30'),
      PackFile('tokenizer.json', 'tokenizer.json', 138550,
          '6fb3c0f1b45ef3738333bef96fe1b31c2d58f6907e2084bd76fa3b51b4d10cba'),
      PackFile('text_conditioner.onnx', 'text_conditioner.onnx', 16388344,
          '24b7d5c2f6d0a18b6dcb4dd9fa129e920cc23fb61ea3b25482277f2ff7c48245'),
      PackFile('flow_lm_main_int8.onnx', 'flow_lm_main_int8.onnx', 76322877,
          'f20493a49b01d6c9b665963946b6c8f45b1c9abcf40865e18d2fd22d2db592f8'),
      PackFile('flow_lm_flow_int8.onnx', 'flow_lm_flow_int8.onnx', 9962530,
          'ea89f62b05fe6dfbdb5a4909b1a3aa9ae1edc2c03aa038d7bdb2bce45c76a4a3'),
      PackFile('mimi_decoder_int8.onnx', 'mimi_decoder_int8.onnx', 22784989,
          '7bea43e9da6077d5f6f6b41cdfa0fb560f35d3b9900b647d21283a38169479ff'),
    ],
  );
}

/// Attribution text for the credits screen (CC-BY-4.0 requires credit to the model and to the Rasa dataset).
const voicePackCredits =
    '''Telugu on-device voice: Indic Tiny TTS Telugu by Sulabh Katiyar (https://huggingface.co/sulabhkatiyar/indic-tiny-tts-telugu), licensed CC-BY-4.0 (https://creativecommons.org/licenses/by/4.0/). The model code is MIT.
Voices trained on the Telugu part of the Rasa dataset by AI4Bharat (CC-BY-4.0, https://huggingface.co/datasets/ai4bharat/Rasa): Praveen Srinivasa Varadhan, Ashwin Sankar, Giri Raju and Mitesh M. Khapra, "Rasa: Building Expressive Speech Synthesis Systems for Indian Languages in Low-resource Settings", INTERSPEECH 2024. Changes by the model author: audio resampled to 24 kHz, some clips removed, text normalised.
Vocoder: Vocos (charactr/vocos-mel-24khz), MIT licence. Number-to-words tables: indic_numtowords by AI4Bharat, MIT licence.
GatiVani changes: the model is run unchanged in ONNX Runtime (MIT); the app adds its own Telugu text normaliser.''';

/// Attribution for the Lyric Lite voice (its licence asks for this line to be shown).
const lyricLiteCredits =
    '''Telugu on-device voice (high quality): Lyric Lite by 10X Technologies (https://huggingface.co/10X-Technologies/lyric-lite-tts-te), used under the Lyric Community License. Powered by Lyric by 10X Technologies.
Built on Kyutai Pocket TTS (CC BY 4.0, https://huggingface.co/kyutai/pocket-tts).
GatiVani changes: the model was converted to ONNX (int8) and is run in ONNX Runtime; the app adds its own Telugu text normaliser.''';
