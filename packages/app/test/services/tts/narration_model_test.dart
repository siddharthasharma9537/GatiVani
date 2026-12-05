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
  _Store(this.manifest, {this.installed = false});
  @override
  final VoicePackManifest manifest;
  bool installed;
  @override
  Future<bool> isInstalled() async => installed;
  @override
  Future<int> installedBytes() async => installed ? manifest.totalBytes : 0;
  @override
  Future<int?> freeBytes() async => 1 << 40;
  @override
  Future<void> install({void Function(int done, int total)? onProgress, CancelFlag? cancel}) async => installed = true;
  @override
  Future<void> delete() async => installed = false;
  @override
  Future<String> readText(String name) async => '{}';
  @override
  Future<Map<String, String>> modelLocations() async => {};
}

class _Engine implements TtsEngine {
  @override
  String get id => 'fake';
  @override
  List<String> get voices => const ['female'];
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Store indic, lyric;
  final built = <String>[];

  NarrationController make() {
    indic = _Store(VoicePackManifest.indicTinyTelugu, installed: true);
    lyric = _Store(VoicePackManifest.lyricLiteTelugu);
    built.clear();
    return NarrationController.test(
      store: indic,
      lyricStore: lyric,
      cache: MemoryAudioCache(),
      systemVoiceAvailable: () async => false,
      engineBuilder: (s) async {
        built.add(s.manifest.id);
        return _Engine();
      },
      playerFactory: _Player.new,
      systemOutputFactory: _System.new,
      mode: OnDeviceMode.asDefault,
      idleRelease: const Duration(milliseconds: 20),
    );
  }

  test('standard model is the default and uses the Indic Tiny pack', () async {
    SharedPreferences.setMockInitialValues({});
    final c = make();
    await c.load();
    expect(c.model, OnDeviceModel.indicTiny);
    expect(c.store.manifest.id, 'indic-tiny-te');
    expect(c.packStatus, PackStatus.installed);
  });

  test('switching to Lyric Lite uses its own pack, status and size, and is remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final c = make();
    await c.load();
    await c.setModel(OnDeviceModel.lyricLite);
    expect(c.store.manifest.id, 'lyric-lite-te');
    expect(c.packStatus, PackStatus.notInstalled); // its pack is not downloaded yet
    expect(c.packTotal, VoicePackManifest.lyricLiteTelugu.totalBytes);

    final again = make(); // a restart reads the saved choice
    await again.load();
    expect(again.model, OnDeviceModel.lyricLite);
  });

  test('the engine is built from the chosen model\'s pack', () async {
    SharedPreferences.setMockInitialValues({});
    final c = make();
    await c.load();
    await c.setModel(OnDeviceModel.lyricLite);
    lyric.installed = true;
    await c.load();
    final r = await c.readerFor('మొదటి వాక్యం ఇక్కడ ఉంది.');
    expect(r, isNotNull);
    await r!.play();
    expect(built, ['lyric-lite-te']);
    r!.dispose();
  });

  test('the Lyric pack is about 126 MB', () {
    final mb = VoicePackManifest.lyricLiteTelugu.totalBytes / (1024 * 1024);
    expect(mb, inInclusiveRange(115, 130));
  });
}
