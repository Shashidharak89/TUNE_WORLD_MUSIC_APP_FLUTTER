import 'dart:async';

import 'package:flutter/foundation.dart';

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
  }) => _send(
    file,
    session: session,
    transport: transport,
    onProgress: onProgress,
    image: false,
  );

  static const audioPreset = String.fromEnvironment(
    'CLOUDINARY_AUDIO_PRESET',
    defaultValue: uploadPreset,
  );
  static const chunkSize = 6 * 1024 * 1024;
  static final imageProgress =
      ValueNotifier<
        ({String name, int sent, int total, UploadSession session})?
      >(null);

  static Future<CloudinaryAsset> uploadImage(
    PlatformFile file, {
    UploadSession? session,
    void Function(int, int)? onProgress,
  }) async {
    final active = session ?? UploadSession();
    try {
      return await _send(
        file,
        session: active,
        image: true,
        onProgress: (sent, total) {
          if (onProgress != null) {
            onProgress(sent, total);
          } else {
            imageProgress.value = (
              name: file.name,
              sent: sent,
              total: total,
              session: active,
            );
          }
        },
      );
    } finally {
      if (imageProgress.value?.session == active) imageProgress.value = null;
    }
  }

  static Future<CloudinaryAsset> _send(
    PlatformFile file, {
    required UploadSession session,
    required bool image,
    Dio? transport,
    void Function(int, int)? onProgress,
  }) async {
    final type = image ? 'image' : 'video';
    final total = await file.length();
    final ext = file.extension?.toLowerCase() ?? '';
    if (chunkSize < 5 * 1024 * 1024 ||
        !(image ? _imageExtensions : _audioExtensions).contains(ext) ||
        total <= 0 ||
        total > (image ? maxImageBytes : maxAudioBytes)) {
      throw const FormatException(
        'Unsupported file, size or chunk configuration.',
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
            'upload_preset': image ? uploadPreset : audioPreset,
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
          session.status = total <= chunkSize
              ? 'Uploading ${image ? "artwork" : "audio"}'
              : 'Uploading chunk ${start ~/ chunkSize + 1}/${(total / chunkSize).ceil()}';
          onProgress?.call(start, total);
          try {
            final response = await client.post(
              'https://api.cloudinary.com/v1_1/$cloudName/$type/upload',
              data: form,
              cancelToken: session.cancelToken,
              options: Options(
                headers: total <= chunkSize
                    ? null
                    : {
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
                  body['resource_type'] != type ||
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
                resourceType: type,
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

class UploadSession {
  final id = List.generate(
    16,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  UploadSession? coverSession;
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
