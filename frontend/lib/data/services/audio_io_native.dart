import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<Uint8List?> readAndDeleteFile(String path) async {
  final file = File(path);
  if (!await file.exists()) return null;
  try {
    return await file.readAsBytes();
  } finally {
    try {
      await file.delete();
    } catch (_) {
      // Ignore cleanup errors.
    }
  }
}

Future<String?> buildTempAudioPath(String filename) async {
  final dir = await getTemporaryDirectory();
  return '${dir.path}/$filename';
}
