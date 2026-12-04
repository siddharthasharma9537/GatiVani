// Dev probe (not part of the app): measures the app's REAL sentence pipeline (SentenceReader + OnDeviceOutput + the Indic Tiny engine
// + JustAudioWavPlayer, as PlaybackService and the Listen bar use them) on a made-up 32-sentence Telugu article, in the browser.
// Build: flutter build web -t tool/tts_stream_probe/main.dart --output build/tts_stream_probe
// The page has a Start button (a click is needed for browser audio). Timings come from performance.now() marks (window.__marks) plus
// DOM media events recorded by the driver script; the per-sentence log is in window.probeLog.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:gativani_app/services/tts/audio_cache.dart';
import 'package:gativani_app/services/tts/indic_tiny/config.dart';
import 'package:gativani_app/services/tts/indic_tiny/engine.dart';
import 'package:gativani_app/services/tts/indic_tiny/runner_factory.dart';
import 'package:gativani_app/services/tts/on_device_output.dart';
import 'package:gativani_app/services/tts/sentence_reader.dart';
import 'package:gativani_app/services/tts/tts_engine.dart';
import 'package:gativani_app/services/tts/voice_pack/pack_manifest.dart';
import 'package:gativani_app/services/tts/voice_pack/voice_pack_store_factory.dart';
import 'package:web/web.dart' as web;

// Made-up article (no newspaper text): dateline, numbers, rupees, percent, grouping, date, quotes, a long sentence.
const article = '''వర్షాలతో జిల్లాలో జనజీవనం అస్తవ్యస్తం
ఈనాడు, హైదరాబాద్: రాష్ట్రంలో గత మూడు రోజులుగా కురుస్తున్న భారీ వర్షాలతో జనజీవనం అస్తవ్యస్తమైంది.
జిల్లాలోని 12 మండలాల్లో చెరువులు నిండిపోయి లోతట్టు ప్రాంతాల్లోకి నీరు చేరింది.
అధికారులు 140 సహాయ శిబిరాలు ఏర్పాటు చేసి బాధితులకు భోజనం, తాగునీరు అందిస్తున్నారు.
ఇప్పటివరకు సుమారు 1,30,650 మంది సురక్షిత ప్రాంతాలకు తరలివెళ్లారని కలెక్టర్ తెలిపారు.
సహాయ చర్యల కోసం ప్రభుత్వం రూ. 15 కోట్లు విడుదల చేసింది.
''ఎవరూ భయపడాల్సిన అవసరం లేదు, ప్రభుత్వం అందరికీ అండగా ఉంటుంది'' అని ముఖ్యమంత్రి అన్నారు.
గురువారం ఉదయం నుంచి వర్షం కొంత తగ్గుముఖం పట్టినట్లు వాతావరణ శాఖ వెల్లడించింది.
అయినప్పటికీ రాబోయే 48 గంటల్లో మరిన్ని చోట్ల భారీ వర్షాలు కురిసే అవకాశం ఉందని హెచ్చరించింది.
రైతులకు కూడా తీవ్ర నష్టం వాటిల్లింది.
సుమారు 85 శాతం పత్తి పంట నీట మునిగిందని వ్యవసాయ శాఖ అంచనా వేసింది.
పంట నష్టం అంచనాలను ఈ నెల 12-11-2026 లోగా సమర్పించాలని అధికారులను ఆదేశించారు.
నష్టపోయిన ప్రతి రైతుకు ఎకరాకు రూ. 10 వేలు చొప్పున పరిహారం ఇస్తామని మంత్రి ప్రకటించారు.
రోడ్లు తెగిపోవడంతో పలు గ్రామాలకు రాకపోకలు నిలిచిపోయాయి.
విద్యుత్ సరఫరా దెబ్బతినడంతో 300 గ్రామాలు అంధకారంలో ఉన్నాయి.
సిబ్బంది రాత్రింబవళ్లు శ్రమించి మరమ్మతులు చేస్తున్నారు.
ఆరోగ్య శాఖ అన్ని శిబిరాల్లో వైద్య బృందాలను ఏర్పాటు చేసింది.
''వర్షాల తర్వాత వచ్చే వ్యాధులపై ప్రత్యేక శ్రద్ధ పెట్టాం'' అని వైద్యాధికారి చెప్పారు.
పాఠశాలలకు శుక్రవారం కూడా సెలవు ప్రకటించారు.
విద్యార్థులు ఇళ్లకే పరిమితం కావాలని విద్యాశాఖ సూచించింది.
నగరంలో ప్రధాన రహదారులపై నీరు నిలవడంతో వాహనదారులు తీవ్ర ఇబ్బందులు పడ్డారు.
ట్రాఫిక్ పోలీసులు 25 చోట్ల మళ్లింపులు అమలు చేశారు.
ప్రజలు అత్యవసరమైతే తప్ప బయటకు రావద్దని పోలీసులు విజ్ఞప్తి చేశారు.
జిల్లా కేంద్రంలోని ప్రభుత్వ ఆసుపత్రిలో అదనంగా 50 పడకలు సిద్ధం చేశారు.
స్వచ్ఛంద సంస్థలు కూడా సహాయ కార్యక్రమాల్లో పాల్గొంటున్నాయి.
దాతలు ఇప్పటివరకు రూ. 2.5 లక్షల విలువైన సామగ్రిని అందజేశారు.
ఇదిలా ఉండగా, కృష్ణా నది ప్రవాహం ప్రమాద స్థాయికి చేరుకోవడంతో దిగువ ప్రాంతాల ప్రజలను అప్రమత్తం చేశారు, ఇప్పటికే 18 గ్రామాలకు హెచ్చరికలు జారీ చేయగా, అవసరమైతే మరో 30 గ్రామాలను ఖాళీ చేయించేందుకు ఏర్పాట్లు పూర్తి చేసినట్లు అధికారులు వెల్లడించారు.
వరద పరిస్థితిని ముఖ్యమంత్రి స్వయంగా సమీక్షించారు.
అధికారులు 24 గంటలూ అందుబాటులో ఉండాలని ఆయన ఆదేశించారు.
కేంద్ర ప్రభుత్వం కూడా సహాయం అందిస్తామని హామీ ఇచ్చింది.
వర్షాలు తగ్గిన తర్వాత పునరావాస చర్యలు ప్రారంభిస్తామని మంత్రి తెలిపారు.
బాధితులు ధైర్యంగా ఉండాలని, ప్రభుత్వం అండగా ఉంటుందని ఆయన భరోసా ఇచ్చారు.''';

void _mark(String label) {
  final w = web.window as JSObject;
  if (w.has('__mark')) w.callMethod<JSAny?>('__mark'.toJS, label.toJS);
}

double _now() => web.window.performance.now();

/// Wraps the real OnDeviceOutput and records when each sentence was prepared, whether it was ready when its turn came, and when
/// it started and ended playing.
class _Timed implements SentenceOutput {
  _Timed(this.inner);
  final OnDeviceOutput inner;
  final Map<String, double> prepareDone = {};
  final Map<String, double> prepareMs = {};
  final log = <Map<String, Object?>>[];

  @override
  String get label => inner.label;
  @override
  double? get realTimeFactor => inner.realTimeFactor;
  @override
  Future<void> init() => inner.init();

  @override
  Future<void> prepare(String text) async {
    final t = _now();
    await inner.prepare(text);
    prepareDone[text] = _now();
    prepareMs[text] = _now() - t;
  }

  @override
  Future<void> play(String text) async {
    final asked = _now();
    final ready = prepareDone[text] != null && prepareDone[text]! <= asked;
    _mark('play_asked');
    await inner.play(text);
    log.add({
      'chars': text.length,
      'ready_before_turn': ready,
      'asked': asked,
      'ended': _now(),
      'prepare_ms': prepareMs[text],
    });
  }

  @override
  Future<void> pause() => inner.pause();
  @override
  Future<void> resume() => inner.resume();
  @override
  Future<void> stop() => inner.stop();
  @override
  Future<void> setSpeed(double s) => inner.setSpeed(s);
  @override
  Future<void> dispose() => inner.dispose();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized(); // just_audio's platform channel needs the binding, as in the app
  final body = web.document.body!;
  body.innerHTML = '<button id="startBtn" style="font-size:28px;padding:20px">Start</button><pre id="log">ready</pre>'.toJS;
  web.document.getElementById('startBtn')!.addEventListener(
      'click',
      ((web.Event _) {
        (web.document.getElementById('startBtn') as web.HTMLButtonElement).disabled = true;
        runZonedGuarded(_run, (e, st) {
          final el = web.document.getElementById('log');
          if (el != null) el.textContent = '${el.textContent}\nERROR: $e\n${st.toString().split('\n').take(6).join('\n')}';
        });
      }).toJS);
}

Future<void> _run() async {
  final logEl = web.document.getElementById('log')!;
  void say(String s) => logEl.textContent = '${logEl.textContent}\n$s';
  final store = createVoicePackStore(VoicePackManifest.indicTinyTelugu);
  if (!await store.isInstalled()) {
    say('installing pack…');
    await store.install();
  }
  final config = IndicTinyConfig.fromJson(await store.readText('config.json'), await store.readText('onnx_manifest.json'));
  final engine = IndicTinyEngine(config: config, runner: createOnnxRunner(await store.modelLocations(), threads: 2));
  final cache = MemoryAudioCache(maxBytes: 64 * 1024 * 1024);
  Future<TtsEngine> factory() async => engine;
  final timed = _Timed(OnDeviceOutput(
      engineFactory: factory,
      voice: 'female',
      cache: cache,
      packVersion: store.manifest.version,
      player: JustAudioWavPlayer()));
  final reader = SentenceReader(primary: timed);
  // The article above has one sentence per line; real narration text has paragraphs (blank line between), so group the lines the
  // way a story reads: headline, then paragraphs of 4 sentences, with a short subheading after the second paragraph.
  final lines = article.split('\n');
  final paras = <String>[lines.first];
  for (var i = 1; i < lines.length; i += 4) {
    paras.add(lines.sublist(i, i + 4 > lines.length ? lines.length : i + 4).join(' '));
    if (paras.length == 3) paras.add('సహాయ చర్యలు ముమ్మరం');
  }
  reader.load(paras.join('\n\n'));
  say('sentences: ${reader.sentences.length}');
  (web.window as JSObject).setProperty('__boundaries'.toJS, jsonEncode([for (final p in reader.parts) p.after.name]).toJS);
  final w = web.window as JSObject;
  w.setProperty('probeReader'.toJS, true.toJS);
  _mark('click_start');
  // Cold model load is part of "time to first sound" for a first-ever listen; report it separately.
  final loadSw = Stopwatch()..start();
  await engine.init();
  _mark('model_loaded');
  say('model loaded in ${loadSw.elapsedMilliseconds} ms');
  var lastIdx = -1;
  reader.addListener(() {
    if (reader.state == ReaderState.error) say('READER ERROR: ${reader.error}');
    if (reader.index != lastIdx) {
      lastIdx = reader.index;
      _mark('idx_${reader.index}');
    }
  });
  _mark('play_called');
  final done = reader.play();
  // Pause / resume / seek test, after ~5 sentences have been heard.
  while (reader.index < 5 && reader.state != ReaderState.ended) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  await Future<void>.delayed(const Duration(milliseconds: 1500));
  _mark('pause_called');
  await reader.pause();
  await Future<void>.delayed(const Duration(seconds: 2));
  _mark('resume_called');
  await reader.resume();
  await Future<void>.delayed(const Duration(seconds: 4));
  _mark('seek_called_to_20');
  await reader.seekToSentence(20);
  await done;
  _mark('ended');
  final res = {
    'sentences': reader.sentences.length,
    'rtf': timed.realTimeFactor,
    'log': timed.log,
    'sentence_chars': [for (final s in reader.sentences) s.length],
  };
  w.setProperty('probeLog'.toJS, jsonEncode(res).toJS);
  w.setProperty('probeDone'.toJS, true.toJS);
  say('done');
  // keep the byte-size reference of the cache to avoid tree-shaking Uint8List
  Uint8List(0);
}
