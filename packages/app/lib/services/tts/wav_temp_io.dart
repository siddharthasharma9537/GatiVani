import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

int _n = 0;

/// Writes [wav] to a temporary file and returns its path. iOS's player (AVPlayer) cannot open a data: URI ("-11828 Cannot Open"),
/// so Android and iOS play the clip from a file.
Future<String?> writeTempWav(Uint8List wav) async {
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/gativani_tts_${DateTime.now().microsecondsSinceEpoch}_${_n++}.wav');
  await f.writeAsBytes(wav, flush: true);
  return f.path;
}

Future<void> deleteTempWav(String path) async {
  try {
    await File(path).delete();
  } catch (_) {}
}
