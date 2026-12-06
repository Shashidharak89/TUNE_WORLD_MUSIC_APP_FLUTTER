import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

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
    required UploadSession session,
    Dio? transport,
    void Function(int bytesSent, int totalBytes)? onProgress,
  }) async {
    const chunkSize = int.fromEnvironment(
      'CLOUDINARY_CHUNK_BYTES',
      defaultValue: 5 * 1024 * 1024,
    );
    final total = await file.length();
    final ext = file.extension?.toLowerCase() ?? '';
    if (chunkSize < 5 * 1024 * 1024 ||
        !_audioExtensions.contains(ext) ||
        total <= 0 ||
        total > maxAudioBytes) {
      throw const FormatException(
        'Unsupported audio file, size or chunk configuration.',
      );
    }
    final client =
        transport ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 30),
            sendTimeout: const Duration(minutes: 5),
            receiveTimeout: const Duration(minutes: 2),
          ),
        );
    try {
      while (session.ack < total) {
        final start = session.ack;
        final end = min(start + chunkSize, total);
        for (var attempt = 0; ; attempt++) {
          session.check();
          final form = FormData.fromMap({
            'upload_preset': const String.fromEnvironment(
              'CLOUDINARY_AUDIO_PRESET',
              defaultValue: 'tune_world_audio_unsigned',
            ),
            'file': MultipartFile.fromStream(
              () => file.xFile.openRead(start, end),
              end - start,
              filename: file.name,
              contentType: _contentType(ext),
            ),
          });
          // Only the file is last in the multipart body. Exclude headers and closing boundary.
          final prefix =
              form.length - (end - start) - (form.boundary.length + 8);
          session.status =
              'Uploading chunk ${start ~/ chunkSize + 1}/${(total / chunkSize).ceil()}';
          onProgress?.call(start, total);
          try {
            final response = await client.post(
              'https://api.cloudinary.com/v1_1/$cloudName/video/upload',
              data: form,
              cancelToken: session.cancelToken,
              options: Options(
                headers: {
                  'X-Unique-Upload-Id': session.id,
                  'Content-Range': 'bytes $start-${end - 1}/$total',
                },
              ),
              onSendProgress: (count, _) {
                final sent =
                    start + (count - prefix).clamp(0, end - start).toInt();
                if (sent == total) session.status = 'Finalizing';
                onProgress?.call(sent, total);
              },
            );
            final body = response.data;
            if (body is! Map)
              throw const FormatException('Invalid Cloudinary response.');
            if (end == total) {
              if (body['done'] == false ||
                  body['resource_type'] != 'video' ||
                  body['bytes'] != total ||
                  body['public_id'] is! String ||
                  Uri.tryParse(body['secure_url']?.toString() ?? '')?.scheme !=
                      'https') {
                throw const FormatException(
                  'Cloudinary did not confirm the complete audio.',
                );
              }
              session.ack = total;
              return session.asset = CloudinaryAsset(
                secureUrl: body['secure_url'],
                publicId: body['public_id'],
                resourceType: 'video',
                format: body['format'] ?? '',
                bytes: total,
                duration: (body['duration'] as num?)?.toDouble(),
              );
            }
            if (body['done'] != false)
              throw const FormatException('Missing chunk acknowledgement.');
            session.ack = end;
            break;
          } on DioException catch (e) {
            final code = e.response?.statusCode;
            if (CancelToken.isCancel(e) ||
                attempt == 3 ||
                (code != null && code < 500 && ![408, 420, 429].contains(code)))
              rethrow;
            session.status = 'Retrying chunk (${attempt + 1}/3)';
            onProgress?.call(start, total);
            await Future.any([
              Future<void>.delayed(Duration(seconds: 1 << attempt)),
              session.cancelToken.whenCancel,
            ]);
          }
        }
      }
      return session.asset!;
    } finally {
      if (transport == null) client.close(force: true);
    }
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

class UploadSession {
  final id = List.generate(
    16,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  CancelToken cancelToken = CancelToken();
  int ack = 0;
  String status = 'Preparing upload';
  String? owner;
  CloudinaryAsset? asset;
  CloudinaryAsset? cover;
  bool committing = false;
  void check() {
    if (cancelToken.isCancelled) throw StateError('Upload cancelled');
  }

  void retry() {
    cancelToken = CancelToken();
    committing = false;
    status = 'Preparing upload';
  }
}
