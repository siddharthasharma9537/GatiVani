import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio_cache.dart';
import 'audio_cache_factory.dart';
import 'indic_tiny/config.dart';
import 'indic_tiny/engine.dart';
import 'indic_tiny/runner_factory.dart';
import 'lyric_lite/config.dart' as lyric;
import 'lyric_lite/engine.dart' as lyric;
import 'lyric_lite/ort_runner.dart' as lyric;
import 'lyric_lite/tokenizer.dart' as lyric;
import 'on_device_output.dart';
import 'sentence_reader.dart';
import 'system_voice_output.dart';
import 'tts_engine.dart';
import 'voice_pack/pack_manifest.dart';
import 'voice_pack/voice_pack_store.dart';
import 'voice_pack/voice_pack_store_factory.dart';

/// Which voice reads a story. `auto` = on-device model when its voice pack is installed, else the device voice, else the cloud.
enum NarrationEngine { auto, onDevice, system, cloud }

/// Build-time switch for the on-device voice: `flutter build ... --dart-define=ONDEVICE_TTS=<value>`.
/// - `optin` (the default when the flag is absent): the Voice settings are there, but listeners keep the cloud voice until they choose
///   another one.
/// - `default`: the on-device / phone voice is the default ("Automatic"), as soon as nothing else is chosen.
/// - `off`: the on-device and phone voices are hidden and never used (the Voice block is not shown, a saved choice is ignored); every
///   story goes to the cloud path. This is the rollback switch.
enum OnDeviceMode {
  off,
  optIn,
  asDefault;

  static OnDeviceMode parse(String v) => switch (v.trim().toLowerCase()) {
        'off' => OnDeviceMode.off,
        'default' => OnDeviceMode.asDefault,
        _ => OnDeviceMode.optIn,
      };
}

const String kOnDeviceTtsFlag = String.fromEnvironment('ONDEVICE_TTS', defaultValue: 'optin');

enum PackStatus { unknown, notInstalled, installing, installed, failed }

/// Which on-device model reads: the small standard voice (Indic Tiny, two voices) or the higher-quality, larger and slower Lyric Lite
/// (one voice). Each has its own voice pack.
enum OnDeviceModel { indicTiny, lyricLite }

/// Settings + voice-pack state + reader factory for on-device narration. [readerFor] returns null when the story should go to
/// the cloud path (the app's existing server narration).
///
/// Memory: the ONNX sessions (about 91 MB of weights) are created on the first sentence, shared by every reader, and closed
/// [idleRelease] after the last reader stopped, so a listener who stops does not keep the model resident.
class NarrationController extends ChangeNotifier {
  NarrationController._({
    VoicePackStore? store,
    VoicePackStore? lyricStore,
    AudioCache? cache,
    this.idleRelease = const Duration(seconds: 90),
    Future<bool> Function()? systemVoiceAvailable,
    Future<TtsEngine> Function(VoicePackStore store)? engineBuilder,
    WavPlayer Function()? playerFactory,
    SentenceOutput Function()? systemOutputFactory,
    OnDeviceMode? mode,
  })  : mode = mode ?? OnDeviceMode.parse(kOnDeviceTtsFlag),
        engine = (mode ?? OnDeviceMode.parse(kOnDeviceTtsFlag)) == OnDeviceMode.asDefault ? NarrationEngine.auto : NarrationEngine.cloud,
        _indicStore = store ?? createVoicePackStore(VoicePackManifest.indicTinyTelugu),
        _lyricStore = lyricStore ?? createVoicePackStore(VoicePackManifest.lyricLiteTelugu),
        _cache = cache ?? LayeredAudioCache(MemoryAudioCache(), createDiskAudioCache()),
        _systemAvailable = systemVoiceAvailable ?? _deviceHasTeluguVoice,
        _engineBuilder = engineBuilder ?? _buildEngine,
        _playerFactory = playerFactory ?? JustAudioWavPlayer.new,
        _systemOutput = systemOutputFactory ?? SystemVoiceOutput.new;

  static final NarrationController i = NarrationController._();

  /// For tests and for building a controller with fakes.
  @visibleForTesting
  factory NarrationController.test({
    required VoicePackStore store,
    VoicePackStore? lyricStore,
    required AudioCache cache,
    required Future<bool> Function() systemVoiceAvailable,
    required Future<TtsEngine> Function(VoicePackStore store) engineBuilder,
    required WavPlayer Function() playerFactory,
    required SentenceOutput Function() systemOutputFactory,
    Duration idleRelease = const Duration(seconds: 90),
    OnDeviceMode mode = OnDeviceMode.optIn,
  }) =>
      NarrationController._(
        mode: mode,
        store: store,
        lyricStore: lyricStore ?? store,
        cache: cache,
        idleRelease: idleRelease,
        systemVoiceAvailable: systemVoiceAvailable,
        engineBuilder: engineBuilder,
        playerFactory: playerFactory,
        systemOutputFactory: systemOutputFactory,
      );

  final VoicePackStore _indicStore;
  final VoicePackStore _lyricStore;
  final AudioCache _cache;
  final Duration idleRelease;
  final Future<bool> Function() _systemAvailable;
  final Future<TtsEngine> Function(VoicePackStore store) _engineBuilder;
  final WavPlayer Function() _playerFactory;
  final SentenceOutput Function() _systemOutput;

  /// The voice pack of the chosen on-device model.
  VoicePackStore get store => model == OnDeviceModel.lyricLite ? _lyricStore : _indicStore;

  /// The on-device model in use (see [OnDeviceModel]). Lyric Lite runs on the phone only, not in the browser.
  OnDeviceModel model = OnDeviceModel.indicTiny;
  bool get lyricAvailable => !kIsWeb;

  static const _kModel = 'tts_model';
  static const _kLastFallback = 'tts_last_fallback';

  /// Why the last on-device reading dropped to the phone voice (failed to start, failed on a sentence, or slower than real time).
  /// Saved so the Voice settings can show it: the switch is otherwise silent.
  String? lastFallbackReason;

  void _recordFallback(String why) {
    lastFallbackReason = why.length > 400 ? why.substring(0, 400) : why;
    notifyListeners();
    SharedPreferences.getInstance().then((p) => p.setString(_kLastFallback, lastFallbackReason!)).catchError((_) => false);
  }

  Future<void> clearLastFallback() async {
    lastFallbackReason = null;
    notifyListeners();
    try {
      (await SharedPreferences.getInstance()).remove(_kLastFallback);
    } catch (_) {}
  }
  static const _kEngine = 'tts_engine';
  static const _kVoice = 'tts_voice';

  /// The build-time mode (see [OnDeviceMode]).
  final OnDeviceMode mode;

  /// False when the on-device and phone voices are switched off at build time: the Voice settings are not shown.
  bool get optionVisible => mode != OnDeviceMode.off;

  /// The engine used when nothing was chosen: the cloud voice, unless the build makes the on-device voice the default.
  NarrationEngine get defaultEngine => mode == OnDeviceMode.asDefault ? NarrationEngine.auto : NarrationEngine.cloud;

  /// The chosen engine. Starts at [defaultEngine]; the saved choice replaces it once [ensureLoaded] / [load] ran.
  NarrationEngine engine;
  String voice = 'female'; // 'female' | 'male'
  PackStatus packStatus = PackStatus.unknown;
  int packDone = 0;
  int packTotal = VoicePackManifest.indicTinyTelugu.totalBytes;
  String? packError;
  bool? _systemOk;
  CancelFlag? _cancel;

  static Future<bool> _deviceHasTeluguVoice() async {
    try {
      final ok = await FlutterTts().isLanguageAvailable('te-IN');
      return ok == true || ok == 1;
    } catch (_) {
      return false;
    }
  }

  static Future<TtsEngine> _buildEngine(VoicePackStore store) async {
    if (store.manifest.id == VoicePackManifest.lyricLiteTelugu.id) {
      return lyric.LyricLiteEngine(
        config: lyric.LyricConfig.fromJson(await store.readText('bundle.json')),
        tokenizer: lyric.LyricTokenizer.fromJson(await store.readText('tokenizer.json')),
        runner: lyric.OrtLyricRunner(await store.modelLocations()),
      );
    }
    final config = IndicTinyConfig.fromJson(await store.readText('config.json'), await store.readText('onnx_manifest.json'));
    final runner = createOnnxRunner(await store.modelLocations(), threads: 2);
    return IndicTinyEngine(config: config, runner: runner);
  }

  Future<void>? _prefsLoaded;

  Future<void> _loadPrefs() async {
    try {
      final p = await SharedPreferences.getInstance();
      engine = NarrationEngine.values.firstWhere((e) => e.name == p.getString(_kEngine), orElse: () => defaultEngine);
      final v = p.getString(_kVoice);
      if (v == 'female' || v == 'male') voice = v!;
      final m = OnDeviceModel.values.firstWhere((e) => e.name == p.getString(_kModel), orElse: () => OnDeviceModel.indicTiny);
      model = (m == OnDeviceModel.lyricLite && !lyricAvailable) ? OnDeviceModel.indicTiny : m;
      packTotal = store.manifest.totalBytes;
      lastFallbackReason = p.getString(_kLastFallback);
    } catch (_) {}
    if (mode == OnDeviceMode.off) engine = NarrationEngine.cloud; // switched off at build time: a saved choice is ignored
    notifyListeners();
  }

  /// Read the saved engine and voice once (later calls return the same result). Call at app start; [readerFor] also waits for it, so
  /// a restart honours the saved choice without anyone opening the Voice settings.
  Future<void> ensureLoaded() => _prefsLoaded ??= _loadPrefs();

  /// Read the saved choices again and look at the voice pack (when the Voice settings or the Listen bar open).
  Future<void> load() async {
    _prefsLoaded = _loadPrefs();
    await _prefsLoaded;
    if (packStatus != PackStatus.installing) {
      packStatus = await store.isInstalled() ? PackStatus.installed : PackStatus.notInstalled;
    }
    notifyListeners();
  }

  Future<void> setEngine(NarrationEngine e) async {
    if (mode == OnDeviceMode.off) return; // nothing but the cloud voice exists in this build
    engine = e;
    notifyListeners();
    try {
      (await SharedPreferences.getInstance()).setString(_kEngine, e.name);
    } catch (_) {}
  }

  /// Switch between the standard and the high-quality on-device model. The shared engine is closed (the next sentence loads the other
  /// one) and the pack status is read again for the model now chosen. Ignored while a pack is downloading.
  Future<void> setModel(OnDeviceModel m) async {
    if (mode == OnDeviceMode.off || m == model || packStatus == PackStatus.installing) return;
    if (m == OnDeviceModel.lyricLite && !lyricAvailable) return;
    await _releaseEngine();
    model = m;
    packTotal = store.manifest.totalBytes;
    packError = null;
    packStatus = await store.isInstalled() ? PackStatus.installed : PackStatus.notInstalled;
    notifyListeners();
    try {
      (await SharedPreferences.getInstance()).setString(_kModel, m.name);
    } catch (_) {}
  }

  Future<void> setVoice(String v) async {
    voice = v;
    notifyListeners();
    try {
      (await SharedPreferences.getInstance()).setString(_kVoice, v);
    } catch (_) {}
  }

  // ------------------------------------------------------------------ voice pack
  Future<void> installPack() async {
    if (packStatus == PackStatus.installing) return;
    packStatus = PackStatus.installing;
    packError = null;
    packDone = 0;
    final cancel = _cancel = CancelFlag();
    notifyListeners();
    try {
      await store.install(
        cancel: cancel,
        onProgress: (d, t) {
          packDone = d;
          packTotal = t;
          notifyListeners();
        },
      );
      packStatus = PackStatus.installed;
    } on DownloadCancelled {
      packStatus = PackStatus.notInstalled;
    } catch (e) {
      packStatus = PackStatus.failed;
      packError = e.toString();
    }
    _cancel = null;
    notifyListeners();
  }

  void cancelInstall() => _cancel?.cancelled = true;

  Future<void> deletePack() async {
    await _releaseEngine();
    await store.delete();
    await _cache.clear();
    packStatus = PackStatus.notInstalled;
    packError = null;
    notifyListeners();
  }

  // ------------------------------------------------------------------ readers
  Future<bool> _hasSystemVoice() async => _systemOk ??= await _systemAvailable();

  int _readers = 0;
  Timer? _idle;
  Future<TtsEngine>? _engineFuture;
  TtsEngine? _engineOpen;

  Future<TtsEngine> _sharedEngine() {
    _idle?.cancel();
    return _engineFuture ??= _engineBuilder(store).then((e) => _engineOpen = e).catchError((Object e) {
      _engineFuture = null;
      throw e;
    });
  }

  Future<void> _releaseEngine() async {
    _idle?.cancel();
    final f = _engineFuture;
    _engineFuture = null;
    _engineOpen = null;
    if (f != null) {
      try {
        await (await f).dispose();
      } catch (_) {}
    }
  }

  void _readerClosed() {
    if (--_readers > 0) return;
    _readers = 0;
    _idle?.cancel();
    _idle = Timer(idleRelease, () => unawaited(_releaseEngine()));
  }

  /// A reader for [text], or null when the cloud path should narrate it.
  Future<SentenceReader?> readerFor(String text, {int startIndex = 0}) async {
    await ensureLoaded();
    // The cloud voice (the default) never even asks the device about its own voices.
    if (mode == OnDeviceMode.off || engine == NarrationEngine.cloud) return null;
    final installed = packStatus == PackStatus.installed || (packStatus == PackStatus.unknown && await store.isInstalled());
    final system = engine != NarrationEngine.cloud && await _hasSystemVoice();
    SentenceOutput? primary;
    SentenceOutput? fallback;
    SentenceOutput onDevice() => OnDeviceOutput(
          engineFactory: () async => _SharedEngine(await _sharedEngine()),
          voice: voice,
          cache: _cache,
          packVersion: store.manifest.version,
          player: _playerFactory(),
        );
    switch (engine) {
      case NarrationEngine.cloud:
        return null;
      case NarrationEngine.system:
        if (!system) return null;
        primary = _systemOutput();
      case NarrationEngine.onDevice:
      case NarrationEngine.auto:
        if (installed) {
          primary = onDevice();
          if (system) fallback = _systemOutput();
        } else if (system) {
          primary = _systemOutput();
        } else {
          return null;
        }
    }
    _readers++;
    final r = _ClosingReader(primary: primary, fallback: fallback, onClosed: _readerClosed);
    r.addListener(() {
      final why = r.fallbackReason;
      if (why != null && why != lastFallbackReason) _recordFallback(why);
    });
    r.load(text, startIndex: startIndex);
    return r;
  }

  @visibleForTesting
  bool get engineResident => _engineOpen != null;

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }
}

/// Tells the controller when a reader is gone so the shared model can be released.
class _ClosingReader extends SentenceReader {
  _ClosingReader({required super.primary, super.fallback, required this.onClosed});
  final void Function() onClosed;
  bool _closed = false;

  @override
  void dispose() {
    if (!_closed) {
      _closed = true;
      onClosed();
    }
    super.dispose();
  }
}

/// The shared engine as seen by one reader: disposing the reader must not close the model the next reader will use.
class _SharedEngine implements TtsEngine {
  _SharedEngine(this._e);
  final TtsEngine _e;
  @override
  String get id => _e.id;
  @override
  List<String> get voices => _e.voices;
  @override
  Future<void> init() => _e.init();
  @override
  Future<TtsAudio> synthesize(String text, {String? voice, double speed = 1.0}) =>
      _e.synthesize(text, voice: voice, speed: speed);
  @override
  Future<void> dispose() async {}
}
