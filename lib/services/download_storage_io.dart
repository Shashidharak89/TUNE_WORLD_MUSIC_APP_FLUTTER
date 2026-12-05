import 'dart:io';
import 'dart:typed_data';

Future<String?> getTuneWorldDownloadDirPath() async {
  try {
    final String directoryPath = Platform.isAndroid
        ? '/storage/emulated/0/Download/TuneWorld'
        : '${Platform.environment['HOME'] ?? Directory.systemTemp.path}/Downloads/TuneWorld';
    final directory = Directory(directoryPath);
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory.path;
  } catch (_) {
    return null;
  }
}

Future<String?> saveDownload(Uint8List bytes, String fileName) async {
  final directory = await getTuneWorldDownloadDirPath();
  if (directory == null) return null;
  final file = File('$directory/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

Future<bool> localFileExists(String path) => File(path).exists();

Future<void> deleteLocalFile(String path) async {
  final file = File(path);
  if (await file.exists()) await file.delete();
}
