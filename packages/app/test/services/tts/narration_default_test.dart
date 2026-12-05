import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gativani_app/services/tts/audio_cache.dart';
import 'package:gativani_app/services/tts/narration_controller.dart';
import 'package:gativani_app/services/tts/on_device_output.dart';
import 'package:gativani_app/services/tts/sentence_reader.dart';
import 'package:gativani_app/services/tts/tts_engine.dart';
import 'package:gativani_app/services/tts/voice_pack/pack_manifest.dart';
import 'package:gativani_app/services/tts/voice_pack/voice_pack_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Store implements VoicePackStore {
  _Store(this.installed);
  final bool installed;
  @override
  VoicePackManifest get manifest => VoicePackManifest.indicTinyTelugu;
  @override
  Future<bool> isInstalled() async => installed;
  @override
  Future<int> installedBytes() async => 0;
  @override
  Future<int?> freeBytes() async => 1 << 40;
  @override
  Future<void> install({void Function(int done, int total)? onProgress, CancelFlag? cancel}) async {}
  @override
  Future<void> delete() async {}
  @override
  Future<String> readText(String name) async => '{}';
  @override
  Future<Map<String, String>> modelLocations() async => {};
}

class _Engine implements TtsEngine {
  @override
  String get id => 'fake';
  @override
  List<String> get voices => const ['female', 'male'];
  @override
  Future<void> init() async {}
  @override
  Future<TtsAudio> synthesize(String text, {String? voice, double speed = 1.0}) async => TtsAudio(Float32List(2400), 24000);
  @override
  Future<void> dispose() async {}
}

class _Player implements WavPlayer {
  @override
  Future<void> play(Uint8List wav, double speed) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> dispose() async {}
}

class _System implements SentenceOutput {
  @override
  String get label => 'system';
  @override
  double? get realTimeFactor => null;
  @override
  Future<void> init() async {}
  @override
  Future<void> prepare(String text) async {}
  @override
  Future<void> play(String text) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> dispose() async {}
}

const _text = 'మొదటి వాక్యం ఇక్కడ ఉంది. రెండో వాక్యం ఇక్కడ ఉంది.';

int systemChecks = 0;

/// A controller as the app would build it at start-up: a new instance each time reads the same saved preferences, like a restart.
NarrationController boot({OnDeviceMode mode = OnDeviceMode.optIn, bool installed = false, bool systemVoice = true}) =>
    NarrationController.test(
      store: _Store(installed),
      cache: MemoryAudioCache(),
      systemVoiceAvailable: () async {
        systemChecks++;
        return systemVoice; // e.g. Chrome offering a Telugu voice
      },
      engineBuilder: (_) async => _Engine(),
      playerFactory: _Player.new,
      systemOutputFactory: _System.new,
      mode: mode,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    systemChecks = 0;
  });

  group('default engine', () {
    test('no saved choice: the cloud voice, even if the browser/phone offers a Telugu voice and the pack is installed', () async {
      final c = boot(installed: true, systemVoice: true);
      expect(c.engine, NarrationEngine.cloud, reason: 'before anything is loaded');
      expect(await c.readerFor(_text), isNull);
      expect(c.engine, NarrationEngine.cloud);
      expect(systemChecks, 0, reason: 'the cloud default never asks the device about its voices');
    });

    test('the build flag "default" makes Automatic the default; "optin" and unknown values keep the cloud default', () async {
      expect(OnDeviceMode.parse('default'), OnDeviceMode.asDefault);
      expect(OnDeviceMode.parse('DEFAULT'), OnDeviceMode.asDefault);
      expect(OnDeviceMode.parse('off'), OnDeviceMode.off);
      expect(OnDeviceMode.parse(' Off '), OnDeviceMode.off);
      expect(OnDeviceMode.parse('optin'), OnDeviceMode.optIn);
      expect(OnDeviceMode.parse(''), OnDeviceMode.optIn);
      expect(OnDeviceMode.parse('nonsense'), OnDeviceMode.optIn);
      expect(kOnDeviceTtsFlag, 'optin', reason: 'with no --dart-define the app is opt-in (cloud by default)');

      final d = boot(mode: OnDeviceMode.asDefault, installed: true);
      expect((await d.readerFor(_text))!.outputLabel, 'on-device');
      final noPack = boot(mode: OnDeviceMode.asDefault, installed: false);
      expect((await noPack.readerFor(_text))!.outputLabel, 'system');
    });

    test('a saved choice wins over the default, in every mode but off', () async {
      SharedPreferences.setMockInitialValues({'tts_engine': 'system', 'tts_voice': 'male'});
      final c = boot();
      await c.ensureLoaded();
      expect(c.engine, NarrationEngine.system);
      expect(c.voice, 'male');
      SharedPreferences.setMockInitialValues({'tts_engine': 'cloud'});
      final d = boot(mode: OnDeviceMode.asDefault);
      await d.ensureLoaded();
      expect(d.engine, NarrationEngine.cloud, reason: 'a listener who picked Online keeps it even when the build defaults to Automatic');
    });

    test('an unknown saved value falls back to the default of the build', () async {
      SharedPreferences.setMockInitialValues({'tts_engine': 'garbage'});
      final c = boot();
      await c.ensureLoaded();
      expect(c.engine, NarrationEngine.cloud);
      final d = boot(mode: OnDeviceMode.asDefault);
      await d.ensureLoaded();
      expect(d.engine, NarrationEngine.auto);
    });
  });

  group('the saved choice is loaded at start, not when Settings opens', () {
    test('restart: choose the phone voice, a brand-new controller uses it on the first story without load()', () async {
      final first = boot();
      await first.setEngine(NarrationEngine.system);
      await first.setVoice('male');

      final afterRestart = boot(); // nothing called load() / ensureLoaded() yet
      expect(afterRestart.engine, NarrationEngine.cloud, reason: 'still the default before it has read the preferences');
      final r = await afterRestart.readerFor(_text); // readerFor itself waits for the saved choice
      expect(r, isNotNull);
      expect(r!.outputLabel, 'system');
      expect(afterRestart.voice, 'male');
    });

    test('restart: a saved "Online voice" is honoured even when the build defaults to Automatic and a phone voice exists', () async {
      final first = boot(mode: OnDeviceMode.asDefault);
      await first.setEngine(NarrationEngine.cloud);
      final afterRestart = boot(mode: OnDeviceMode.asDefault, installed: true);
      expect(await afterRestart.readerFor(_text), isNull);
      expect(systemChecks, 0);
    });

    test('restart: a saved on-device choice with the pack installed reads on the device', () async {
      final first = boot(installed: true);
      await first.setEngine(NarrationEngine.onDevice);
      final afterRestart = boot(installed: true);
      expect((await afterRestart.readerFor(_text))!.outputLabel, 'on-device');
    });

    test('ensureLoaded reads the preferences once; load() reads them again', () async {
      final c = boot();
      await c.ensureLoaded();
      SharedPreferences.setMockInitialValues({'tts_engine': 'system'});
      await c.ensureLoaded();
      expect(c.engine, NarrationEngine.cloud, reason: 'second ensureLoaded does not re-read');
      await c.load();
      expect(c.engine, NarrationEngine.system);
    });
  });

  group('build switch off (rollback)', () {
    test('the on-device option is hidden, every story goes to the cloud, whatever was saved', () async {
      SharedPreferences.setMockInitialValues({'tts_engine': 'onDevice', 'tts_voice': 'male'});
      final c = boot(mode: OnDeviceMode.off, installed: true, systemVoice: true);
      expect(c.optionVisible, false);
      expect(await c.readerFor(_text), isNull);
      expect(c.engine, NarrationEngine.cloud);
      expect(systemChecks, 0);
    });

    test('choices cannot be changed or saved while off, and the saved value is left alone for a later build', () async {
      SharedPreferences.setMockInitialValues({'tts_engine': 'system'});
      final c = boot(mode: OnDeviceMode.off);
      await c.ensureLoaded();
      await c.setEngine(NarrationEngine.onDevice);
      expect(c.engine, NarrationEngine.cloud);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('tts_engine'), 'system');
    });

    test('with the switch on (opt-in or default) the option is visible', () {
      expect(boot().optionVisible, true);
      expect(boot(mode: OnDeviceMode.asDefault).optionVisible, true);
    });
  });
}
