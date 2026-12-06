import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_picker_linux/file_picker_linux.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tune_world/services/cloudinary_upload_service.dart';

void main() {
  for (final size in [8192, 6 * 1024 * 1024 + 19]) {
    test(
      'one asset from $size bytes, retries reuse range and session',
      () async {
        final dir = await Directory.systemTemp.createTemp();
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/song.mp3');
        await file.writeAsBytes(List.filled(size, 37));
        final session = UploadSession();
        final dio = Dio();
        final ranges = <String>[];
        var ack = 0;
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) async {
              expect(
                options.headers['X-Unique-Upload-Id'],
                size == 8192 ? null : session.id,
              );
              final range = options.headers['Content-Range'] as String? ?? '';
              ranges.add(range);
              final form = options.data as FormData;
              final part = form.files.single.value;
              var count = 0;
              await for (final data in part.finalize()) {
                count += data.length;
                options.onSendProgress?.call(
                  form.length - part.length - form.boundary.length - 8 + count,
                  form.length,
                );
              }
              expect(
                range,
                size == 8192 ? '' : 'bytes $ack-${ack + count - 1}/$size',
              );
              if (ranges.length == 1) {
                handler.reject(
                  DioException(
                    requestOptions: options,
                    type: DioExceptionType.connectionError,
                  ),
                );
                return;
              }
              ack += count;
              handler.resolve(
                Response(
                  requestOptions: options,
                  data: ack < size
                      ? {'done': false}
                      : {
                          'done': true,
                          'resource_type': 'video',
                          'public_id': 'song',
                          'bytes': size,
                          'secure_url': 'https://example.org/song.mp3',
                        },
                ),
              );
            },
          ),
        );
        var sent = 0;
        final asset = await CloudinaryUploadService.uploadAudio(
          LinuxPlatformFile.fromPath(file.path),
          session: session,
          transport: dio,
          onProgress: (value, total) {
            expect(value, inInclusiveRange(0, total));
            sent = value;
          },
        );
        expect(ranges.first, ranges[1]);
        expect(sent, size);
        expect(ack, asset.bytes);
        expect(ranges.length, size == 8192 ? 2 : 3);
      },
    );
  }
  test(
    'cancel after a failed chunk prevents retries and finalization',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final file = await File('${dir.path}/cancel.mp3').writeAsBytes([1, 2, 3]);
      final session = UploadSession();
      final dio = Dio();
      var requests = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests++;
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.connectionError,
              ),
            );
          },
        ),
      );
      await expectLater(
        CloudinaryUploadService.uploadAudio(
          LinuxPlatformFile.fromPath(file.path),
          session: session,
          transport: dio,
          onProgress: (_, __) {
            if (session.status.startsWith('Retrying'))
              session.cancelToken.cancel();
          },
        ),
        throwsStateError,
      );
      expect(requests, 1);
      expect(session.asset, isNull);
      expect(session.ack, 0);
    },
  );
}
