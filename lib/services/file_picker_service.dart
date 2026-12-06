import 'package:file_picker/file_picker.dart';

class FilePickerService {
  static Future<List<PlatformFile>> pickFiles({
    required FileType type,
    bool allowMultiple = false,
  }) async {
    return FilePicker.pickFiles(
      type: type,
      allowMultiple: allowMultiple,
      withData: type != FileType.audio,
    );
  }
}
