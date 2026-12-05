import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;

/// Direct unsigned uploads to the Cloudinary account used by the FoundIT
/// reference project. These values are identifiers, not API secrets.
class CloudinaryUploadService {
  static const String cloudName = String.fromEnvironment(
    'CLOUDINARY_CLOUD_NAME',
    defaultValue: 'c1cbvjnj',
  );
  static const String uploadPreset = String.fromEnvironment(
    'CLOUDINARY_UNSIGNED_PRESET',
    defaultValue: 'foundit_unsigned',
  );

  static const int maxAudioBytes = 100 * 1024 * 1024;
  static const int maxImageBytes = 10 * 1024 * 1024;

  static const Set<String> _audioExtensions = {
    'mp3',
    'm4a',
    'aac',
    'wav',
    'ogg',
    'oga',
    'flac',
    'opus',
  };
  static const Set<String> _imageExtensions = {'jpg', 'jpeg', 'png', 'webp'};

  /// Uploads an audio file as a Cloudinary `video` resource. Cloudinary uses
  /// the video resource type for audio assets.
  static Future<CloudinaryAsset> uploadAudio(
    PlatformFile file, {
    void Function(int bytesSent, int totalBytes)? onProgress,
  }) {
    return _upload(
      file,
      resourceType: 'video',
      supportedExtensions: _audioExtensions,
      maxBytes: maxAudioBytes,
      onProgress: onProgress,
    );
  }

  /// Uploads a cover image as a Cloudinary `image` resource.
  static Future<CloudinaryAsset> uploadImage(
    PlatformFile file, {
    void Function(int bytesSent, int totalBytes)? onProgress,
  }) {
    return _upload(
      file,
      resourceType: 'image',
      supportedExtensions: _imageExtensions,
      maxBytes: maxImageBytes,
      onProgress: onProgress,
    );
  }

  static Future<CloudinaryAsset> _upload(
    PlatformFile file, {
    required String resourceType,
    required Set<String> supportedExtensions,
    required int maxBytes,
    void Function(int bytesSent, int totalBytes)? onProgress,
  }) async {
    if (cloudName.isEmpty || uploadPreset.isEmpty) {
      throw StateError(
        'Cloudinary cloud name and unsigned preset are required.',
      );
    }
    final extension = file.extension?.toLowerCase() ?? '';
    if (!supportedExtensions.contains(extension)) {
      throw FormatException('Unsupported .$extension file: ${file.name}');
    }
    final fileLength = await file.length();
    if (fileLength <= 0) {
      throw FormatException('The selected file is empty.');
    }
    if (fileLength > maxBytes) {
      final limitMb = maxBytes ~/ (1024 * 1024);
      throw FormatException('File exceeds the $limitMb MB upload limit.');
    }

    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw FormatException(
        'The selected file is empty or exceeds the upload limit.',
      );
    }

    final request =
        _MultipartRequestWithProgress(
            'POST',
            Uri.https(
              'api.cloudinary.com',
              '/v1_1/$cloudName/$resourceType/upload',
            ),
            onProgress: onProgress,
          )
          ..fields['upload_preset'] = uploadPreset
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              bytes,
              filename: file.name,
              contentType: _contentType(extension),
            ),
          );

    final streamed = await request.send().timeout(const Duration(minutes: 5));
    final response = await http.Response.fromStream(streamed);
    final body = jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final errorBody = body is Map<String, dynamic> ? body['error'] : null;
      final message = errorBody is Map
          ? errorBody['message']?.toString()
          : null;
      throw Exception(
        message ?? 'Cloudinary upload failed (${response.statusCode}).',
      );
    }
    if (body is! Map<String, dynamic> || body['secure_url'] == null) {
      throw const FormatException(
        'Cloudinary returned an unexpected upload response.',
      );
    }

    return CloudinaryAsset(
      secureUrl: body['secure_url'].toString(),
      publicId: body['public_id']?.toString() ?? '',
      resourceType: body['resource_type']?.toString() ?? resourceType,
      // Only expose a MIME type when Cloudinary returned the stored format.
      // The file extension is a request hint, not verified asset metadata.
      format: body['format']?.toString() ?? '',
      bytes: (body['bytes'] as num?)?.toInt() ?? bytes.length,
      duration: (body['duration'] as num?)?.toDouble(),
    );
  }

  static http.MediaType _contentType(String extension) {
    const types = {
      'mp3': 'audio/mpeg',
      'm4a': 'audio/mp4',
      'aac': 'audio/aac',
      'wav': 'audio/wav',
      'ogg': 'audio/ogg',
      'oga': 'audio/ogg',
      'flac': 'audio/flac',
      'opus': 'audio/opus',
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'png': 'image/png',
      'webp': 'image/webp',
    };
    return http.MediaType.parse(types[extension] ?? 'application/octet-stream');
  }
}

class CloudinaryAsset {
  const CloudinaryAsset({
    required this.secureUrl,
    required this.publicId,
    required this.resourceType,
    required this.format,
    required this.bytes,
    this.duration,
  });

  final String secureUrl;
  final String publicId;
  final String resourceType;
  final String format;
  final int bytes;
  final double? duration;

  String? get audioMimeType {
    const types = {
      'aac': 'audio/aac',
      'aif': 'audio/aiff',
      'aiff': 'audio/aiff',
      'amr': 'audio/amr',
      'flac': 'audio/flac',
      'm4a': 'audio/mp4',
      'mp3': 'audio/mpeg',
      'oga': 'audio/ogg',
      'ogg': 'audio/ogg',
      'opus': 'audio/opus',
      'wav': 'audio/wav',
      'webm': 'audio/webm',
    };
    return types[format.toLowerCase()];
  }
}

class _MultipartRequestWithProgress extends http.MultipartRequest {
  _MultipartRequestWithProgress(super.method, super.url, {this.onProgress});

  final void Function(int bytesSent, int totalBytes)? onProgress;

  @override
  http.ByteStream finalize() {
    final stream = super.finalize();
    if (onProgress == null) return stream;

    final total = contentLength;
    var sent = 0;
    final transformer = StreamTransformer<List<int>, List<int>>.fromHandlers(
      handleData: (data, sink) {
        sent += data.length;
        onProgress!(sent, total);
        sink.add(data);
      },
    );
    return http.ByteStream(stream.transform(transformer));
  }
}
