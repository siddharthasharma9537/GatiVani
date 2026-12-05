import 'dart:typed_data';

/// The browser plays a data: URI; there is no file to write.
Future<String?> writeTempWav(Uint8List wav) async => null;

Future<void> deleteTempWav(String path) async {}
