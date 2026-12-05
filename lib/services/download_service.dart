import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/audio_model.dart';
import 'download_storage.dart' as storage;

class DownloadService {
  static const String _prefsKey = 'tuneworld_downloaded_tracks';

  // Get path to TuneWorld folder in Downloads directory
  static Future<String?> getTuneWorldDownloadDirPath() async {
    return storage.getTuneWorldDownloadDirPath();
  }

  // Download audio track to disk and persist offline metadata
  static Future<bool> downloadAudioTrack(
    AudioModel audio, {
    Function(double progress)? onProgress,
  }) async {
    try {
      final response = await http.get(Uri.parse(audio.audioUrl));
      if (response.statusCode != 200) {
        throw Exception(
          'Failed to download audio bytes (HTTP ${response.statusCode})',
        );
      }

      final bytes = response.bodyBytes;
      String sanitizedName = audio.name
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      if (sanitizedName.isEmpty) sanitizedName = 'audio_${audio.id}';

      String localFilePath = audio.audioUrl;
      String localThumbnailPath = audio.thumbnailImageUrl;

      final ext = audio.audioUrl.toLowerCase().contains('.m4a')
          ? '.m4a'
          : '.mp3';
      final savedAudio = await storage.saveDownload(
        bytes,
        '$sanitizedName$ext',
      );
      if (savedAudio != null) localFilePath = savedAudio;

      if (audio.thumbnailImageUrl.isNotEmpty &&
          audio.thumbnailImageUrl.startsWith('http')) {
        try {
          final thumbRes = await http.get(Uri.parse(audio.thumbnailImageUrl));
          if (thumbRes.statusCode == 200) {
            final savedThumb = await storage.saveDownload(
              thumbRes.bodyBytes,
              '.thumb_$sanitizedName.jpg',
            );
            if (savedThumb != null) localThumbnailPath = savedThumb;
          }
        } catch (e) {
          debugPrint('Thumbnail download warning: $e');
        }
      }

      // Save to SharedPreferences offline metadata
      final prefs = await SharedPreferences.getInstance();
      final String? existingJson = prefs.getString(_prefsKey);
      List<dynamic> list = existingJson != null ? jsonDecode(existingJson) : [];

      final index = list.indexWhere((item) => item['id'] == audio.id);
      final downloadItem = {
        'id': audio.id,
        'name': audio.name,
        'userId': audio.userId,
        'userName': audio.userName ?? 'Tune World Artist',
        'audioUrl': localFilePath,
        'remoteAudioUrl': audio.audioUrl,
        'thumbnailImageUrl': localThumbnailPath,
        'remoteThumbnailUrl': audio.thumbnailImageUrl,
        'visibility': audio.visibility,
        'downloadedAt': DateTime.now().toIso8601String(),
      };

      if (index != -1) {
        list[index] = downloadItem;
      } else {
        list.add(downloadItem);
      }

      await prefs.setString(_prefsKey, jsonEncode(list));
      return true;
    } catch (e) {
      print('Download service error: $e');
      return false;
    }
  }

  // Get list of all offline downloaded audio tracks
  static Future<List<AudioModel>> getDownloadedTracks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? existingJson = prefs.getString(_prefsKey);
      if (existingJson == null || existingJson.isEmpty) return [];

      final List<dynamic> list = jsonDecode(existingJson);
      List<AudioModel> result = [];

      for (var item in list) {
        String localUrl = item['audioUrl'] ?? '';
        String localThumb = item['thumbnailImageUrl'] ?? '';

        if (!kIsWeb &&
            localUrl.startsWith('/') &&
            !await storage.localFileExists(localUrl)) {
          localUrl = item['remoteAudioUrl'] ?? localUrl;
        }

        if (!kIsWeb &&
            localThumb.startsWith('/') &&
            !await storage.localFileExists(localThumb)) {
          localThumb = item['remoteThumbnailUrl'] ?? localThumb;
        }

        result.add(
          AudioModel(
            id: item['id'] ?? '',
            name: item['name'] ?? 'Downloaded Track',
            userId: item['userId'] ?? '',
            userName: item['userName'] ?? 'Tune World Artist',
            audioUrl: localUrl,
            thumbnailImageUrl: localThumb,
            visibility: item['visibility'] ?? 'public',
            createdAt: item['downloadedAt'] != null
                ? DateTime.tryParse(item['downloadedAt'])
                : null,
          ),
        );
      }
      return result;
    } catch (e) {
      print('Error reading downloaded tracks: $e');
      return [];
    }
  }

  // Delete downloaded track
  static Future<bool> deleteDownloadedTrack(String audioId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? existingJson = prefs.getString(_prefsKey);
      if (existingJson == null) return false;

      List<dynamic> list = jsonDecode(existingJson);
      final index = list.indexWhere((item) => item['id'] == audioId);
      if (index != -1) {
        final localUrl = list[index]['audioUrl'] ?? '';
        final localThumb = list[index]['thumbnailImageUrl'] ?? '';

        if (!kIsWeb && localUrl.startsWith('/'))
          await storage.deleteLocalFile(localUrl);

        if (!kIsWeb && localThumb.startsWith('/'))
          await storage.deleteLocalFile(localThumb);

        list.removeAt(index);
        await prefs.setString(_prefsKey, jsonEncode(list));
        return true;
      }
    } catch (e) {
      print('Error deleting downloaded track: $e');
    }
    return false;
  }
}
