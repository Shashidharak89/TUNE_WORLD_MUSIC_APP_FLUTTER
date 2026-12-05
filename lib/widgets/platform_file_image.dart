import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// Preview for files selected on Android, desktop, or the browser.
class PlatformFileImage extends StatelessWidget {
  const PlatformFileImage({
    required this.file,
    this.fit = BoxFit.cover,
    super.key,
  });

  final PlatformFile file;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: file.readAsBytes(),
    builder: (context, snapshot) {
      if (snapshot.hasData) return Image.memory(snapshot.data!, fit: fit);
      if (snapshot.hasError) {
        return const Center(
          child: Icon(Icons.broken_image_outlined, color: Colors.white38),
        );
      }
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    },
  );
}
