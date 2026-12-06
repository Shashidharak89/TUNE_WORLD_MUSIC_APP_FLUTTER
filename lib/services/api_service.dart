import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';

import '../models/audio_model.dart';
import '../models/playlist_model.dart';
import 'cloudinary_upload_service.dart';

/// Firestore-backed repository surface retained under its historic class name
/// so the existing Provider layer and screens can be migrated incrementally.
class ApiService {
  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static final FirebaseAuth _auth = FirebaseAuth.instance;

  static String _uid([String? expectedUid]) {
    final current = _auth.currentUser;
    if (current == null) throw StateError('Sign in to continue.');
    if (expectedUid != null &&
        expectedUid.isNotEmpty &&
        expectedUid != current.uid) {
      throw StateError('Your session changed. Sign in again.');
    }
    return current.uid;
  }

  static DateTime? _asDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  static Map<String, dynamic> _documentMap(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final rawData = document.data();
    if (rawData == null) return {'_id': document.id};
    final data = Map<String, dynamic>.from(rawData);
    data['_id'] = document.id;
    final createdAt = _asDate(data['createdAt']);
    if (createdAt != null) data['createdAt'] = createdAt.toIso8601String();
    return data;
  }

  static const likedPlaylistId = 'virtual/liked';

  static Query<Map<String, dynamic>> _likes(String uid) =>
      _db.collection('likedSongs').where('userId', isEqualTo: _uid(uid));

  static Stream<bool> isLiked(String uid, String audioId) =>
      _likes(uid)
          .where('audioId', isEqualTo: audioId)
          .snapshots()
          .map((snapshot) => snapshot.docs.isNotEmpty);

  static Future<void> setLiked(String uid, String audioId, bool liked) {
    final ref = _db.collection('likedSongs').doc('${_uid(uid)}__$audioId');
    return liked
        ? ref.set({
            'userId': uid,
            'audioId': audioId,
            'createdAt': FieldValue.serverTimestamp(),
          })
        : ref.delete();
  }

  static Stream<List<AudioModel>> likedTracks(String uid) =>
      _likes(uid).snapshots().asyncMap((snapshot) async {
        final docs = snapshot.docs.toList()
          ..sort((a, b) {
            int time(QueryDocumentSnapshot doc) =>
                (doc['createdAt'] as Timestamp?)?.microsecondsSinceEpoch ?? 0;
            return time(b).compareTo(time(a));
          });
        final tracks = <AudioModel>[];
        for (var i = 0; i < docs.length; i += 20) {
          final batch = await Future.wait(
            docs.skip(i).take(20).map((like) async {
              try {
                final track = await _db
                    .collection('audios')
                    .doc(like['audioId'] as String)
                    .get();
                return track.exists
                    ? AudioModel.fromJson(_documentMap(track))
                    : null;
              } on FirebaseException catch (e) {
                if (e.code == 'permission-denied') return null;
                rethrow;
              }
            }),
          );
          tracks.addAll(batch.whereType<AudioModel>());
        }
        return tracks;
      });

  static Query<Map<String, dynamic>> _search(
    Query<Map<String, dynamic>> query,
    String? search,
  ) {
    final term = search?.trim().toLowerCase() ?? '';
    if (term.isEmpty) return query;
    return query
        .where('nameLowercase', isGreaterThanOrEqualTo: term)
        .where('nameLowercase', isLessThanOrEqualTo: '$term\uf8ff')
        .orderBy('nameLowercase')
        .orderBy('createdAt', descending: true);
  }

  static Future<Map<String, dynamic>> _pageCollection({
    required String collection,
    required String responseKey,
    required int page,
    required int pageSize,
    String? search,
    String? ownerUid,
    bool publicOnly = false,
  }) async {
    Query<Map<String, dynamic>> query = _db.collection(collection);
    if (ownerUid != null) query = query.where('userId', isEqualTo: ownerUid);
    if (publicOnly) query = query.where('visibility', isEqualTo: 'public');
    query = _search(query, search);
    if ((search ?? '').trim().isEmpty)
      query = query.orderBy('createdAt', descending: true);

    final safePage = page < 1 ? 1 : page;
    final safePageSize = pageSize < 1 ? 1 : pageSize.clamp(1, 100).toInt();
    final snapshot = await query.limit(safePage * safePageSize).get();
    final pageDocs = snapshot.docs
        .skip((safePage - 1) * safePageSize)
        .take(safePageSize);
    final effectiveCount = (await query.count().get()).count ?? 0;

    return {
      responseKey: pageDocs.map((doc) {
        final data = _documentMap(doc);
        _audioCache[doc.id] = AudioModel.fromJson(data);
        return data;
      }).toList(),
      'pagination': {
        'page': safePage,
        'pageSize': safePageSize,
        'totalItems': effectiveCount,
        'totalPages': effectiveCount == 0
            ? 1
            : (effectiveCount / safePageSize).ceil(),
      },
    };
  }

  static Future<Map<String, dynamic>> getPublicAudios({
    required int page,
    required int pageSize,
    String? search,
  }) => _pageCollection(
    collection: 'audios',
    responseKey: 'audios',
    page: page,
    pageSize: pageSize,
    search: search,
    publicOnly: true,
  );

  static Future<Map<String, dynamic>> getMyAudios({
    required String token,
    required int page,
    required int pageSize,
    String? search,
  }) => _pageCollection(
    collection: 'audios',
    responseKey: 'audios',
    page: page,
    pageSize: pageSize,
    search: search,
    ownerUid: _uid(token),
  );

  static final Map<String, AudioModel> _audioCache = {};
  static final Map<String, List<String>> _sourceIdCache = {};
  static List<AudioModel> cachedAudios(List<String> ids) =>
      ids.map((id) => _audioCache[id]).whereType<AudioModel>().toList();

  static Future<List<AudioModel>> getAudiosByIds(List<String> ids) async {
    final missing = ids.where((id) => !_audioCache.containsKey(id)).toSet();
    for (final batch in _chunks(missing.toList(), 30)) {
      final snapshots = await Future.wait(
        batch.map((id) async {
          try {
            return await _db.collection('audios').doc(id).get();
          } on FirebaseException catch (error) {
            if (error.code == 'permission-denied' || error.code == 'not-found')
              return null;
            rethrow;
          }
        }),
      );
      for (final doc
          in snapshots.whereType<DocumentSnapshot<Map<String, dynamic>>>()) {
        if (doc?.exists == true)
          _audioCache[doc!.id] = AudioModel.fromJson(_documentMap(doc));
      }
    }
    return ids.map((id) => _audioCache[id]).whereType<AudioModel>().toList();
  }

  static Future<List<String>> eligibleAudioIds(
    String source, {
    String? token,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? 'guest';
    final key = '$uid:$source';
    final cached = _sourceIdCache[key];
    if (cached != null) return cached;
    List<String> ids = [];
    if (source == likedPlaylistId) {
      final likes = await _likes(_uid(token)).get();
      ids = likes.docs.map((like) => like['audioId'] as String).toList();
    } else if (source.startsWith('playlist:')) {
      final links = await _db
          .collection('audioPlaylists')
          .where('playlistId', isEqualTo: source.substring(9))
          .orderBy('createdAt')
          .get();
      ids = links.docs.map((link) => link['audioId'] as String).toList();
    } else {
      var query = _db
          .collection('audios')
          .where('visibility', isEqualTo: 'public')
          .orderBy('createdAt');
      final docs = await query.get();
      ids = docs.docs.map((doc) => doc.id).toList();
      if (token != null) {
        final own = await _db
            .collection('audios')
            .where('userId', isEqualTo: _uid(token))
            .get();
        ids.addAll(own.docs.map((doc) => doc.id));
      }
    }
    _sourceIdCache[key] = ids.toSet().toList();
    return _sourceIdCache[key]!;
  }

  static Future<List<String>> eligiblePlaylistAudioIds(
    String playlistId,
  ) async {
    final links = await _db
        .collection('audioPlaylists')
        .where('playlistId', isEqualTo: playlistId)
        .orderBy('createdAt')
        .get();
    return links.docs.map((link) => link['audioId'] as String).toList();
  }

  static Future<AudioModel> uploadAudio({
    required String token,
    required String name,
    required String visibility,
    required PlatformFile audioFile,
    required UploadSession session,
    PlatformFile? thumbnailFile,
    void Function(int bytesSent, int totalBytes)? onProgress,
  }) async {
    final uid = _uid(token);
    final profile = await _db.collection('users').doc(uid).get();
    final ownerName =
        (profile.data()?['name'] as String?) ??
        _auth.currentUser?.displayName ??
        '';
    session.owner ??= uid;
    if (session.owner != uid)
      throw StateError('Sign in with the original upload account.');
    session.check();
    final total =
        await audioFile.length() + (await thumbnailFile?.length() ?? 0);
    final audio =
        session.asset ??
        await CloudinaryUploadService.uploadAudio(
          audioFile,
          session: session,
          onProgress: (sent, _) => onProgress?.call(sent, total),
        );
    session.check();
    session.status = 'Finalizing';
    onProgress?.call(audio.bytes, total);
    final thumbnail = thumbnailFile == null
        ? null
        : session.cover ??= await CloudinaryUploadService.uploadImage(
            thumbnailFile,
            session: (session.coverSession ??= UploadSession())
              ..cancelToken = session.cancelToken,
            onProgress: (sent, _) {
              session.status = 'Artwork · ${session.coverSession!.status}';
              onProgress?.call(audio.bytes + sent, total);
            },
          );
    session.check();
    _uid(token);
    session.status = 'Finalizing';
    session.committing = true;
    onProgress?.call(total, total);
    final now = FieldValue.serverTimestamp();
    final ref = _db.collection('audios').doc(session.id);
    await ref.set({
      'name': name.trim(),
      'nameLowercase': name.trim().toLowerCase(),
      'userId': uid,
      'userName': ownerName,
      'audioUrl': audio.secureUrl,
      'thumbnailImageUrl': thumbnail?.secureUrl ?? '',
      'visibility': _normalizeVisibility(visibility),
      'cloudinaryPublicId': audio.publicId,
      'cloudinaryResourceType': audio.resourceType,
      'mediaType': 'audio',
      'bytes': audio.bytes,
      'createdAt': now,
      'updatedAt': now,
      if (audio.duration != null) 'duration': audio.duration,
      if (audio.audioMimeType != null) 'mimeType': audio.audioMimeType,
    });
    session.status = 'Completed';
    onProgress?.call(total, total);
    return AudioModel(
      id: ref.id,
      name: name.trim(),
      userId: uid,
      userName: ownerName,
      audioUrl: audio.secureUrl,
      thumbnailImageUrl: thumbnail?.secureUrl ?? '',
      visibility: _normalizeVisibility(visibility),
      createdAt: DateTime.now(),
      mediaType: 'audio',
      mimeType: audio.audioMimeType,
      cloudinaryPublicId: audio.publicId,
      cloudinaryResourceType: audio.resourceType,
      bytes: audio.bytes,
      duration: audio.duration,
    );
  }

  static String _normalizeVisibility(String visibility) =>
      const {'public', 'private', 'unlisted'}.contains(visibility)
      ? visibility
      : 'public';

  static Future<AudioModel> updateAudio({
    required String token,
    required String audioId,
    String? name,
    String? visibility,
    PlatformFile? thumbnailFile,
    String? thumbnailImageUrl,
  }) async {
    final uid = _uid(token);
    final ref = _db.collection('audios').doc(audioId);
    final existing = await ref.get();
    if (!existing.exists || existing.data()?['userId'] != uid) {
      throw StateError('Audio not found or you do not own it.');
    }
    final updates = <String, dynamic>{
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (name != null) {
      updates['name'] = name.trim();
      updates['nameLowercase'] = name.trim().toLowerCase();
    }
    if (visibility != null)
      updates['visibility'] = _normalizeVisibility(visibility);
    if (thumbnailImageUrl != null)
      updates['thumbnailImageUrl'] = thumbnailImageUrl;
    if (thumbnailFile != null) {
      final asset = await CloudinaryUploadService.uploadImage(thumbnailFile);
      updates['thumbnailImageUrl'] = asset.secureUrl;
      updates['thumbnailCloudinaryPublicId'] = asset.publicId;
    }
    await ref.update(updates);
    final updated = {...existing.data()!, ...updates};
    updated['createdAt'] = _asDate(existing.data()?['createdAt'])
        ?.toIso8601String();
    updated['_id'] = audioId;
    return AudioModel.fromJson(updated);
  }

  static Future<void> deleteAudio({
    required String token,
    required String audioId,
  }) async {
    final uid = _uid(token);
    final ref = _db.collection('audios').doc(audioId);
    final existing = await ref.get();
    if (!existing.exists || existing.data()?['userId'] != uid) {
      throw StateError('Audio not found or you do not own it.');
    }
    final relations = await _db
        .collection('audioPlaylists')
        .where('audioId', isEqualTo: audioId)
        .get();
    for (var start = 0; start < relations.docs.length; start += 400) {
      final batch = _db.batch();
      for (final relation in relations.docs.skip(start).take(400)) {
        batch.delete(relation.reference);
      }
      await batch.commit();
    }
    await ref.delete();
    // Cloudinary unsigned uploads cannot securely delete assets. Existing assets
    // are retained; deletion requires a trusted server-side signed operation.
  }

  static Future<void> bulkDeleteAudios({
    required String token,
    required List<String> audioIds,
  }) async {
    final uid = _uid(token);
    for (final chunk in _chunks(audioIds, 30)) {
      final snapshots = await Future.wait(
        chunk.map((id) => _db.collection('audios').doc(id).get()),
      );
      final owned = snapshots
          .where((doc) => doc.exists && doc.data()?['userId'] == uid)
          .toList();
      if (owned.isEmpty) continue;
      for (final audioChunk in _chunks(owned, 30)) {
        final relations = await Future.wait(
          audioChunk.map(
            (audio) => _db
                .collection('audioPlaylists')
                .where('audioId', isEqualTo: audio.id)
                .get(),
          ),
        );
        final relationDocs = relations.expand((query) => query.docs).toList();
        for (final relationChunk in _chunks(relationDocs, 400)) {
          final batch = _db.batch();
          for (final relation in relationChunk) {
            batch.delete(relation.reference);
          }
          await batch.commit();
        }
      }
      for (final docChunk in _chunks(owned, 400)) {
        final batch = _db.batch();
        for (final doc in docChunk) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
    }
  }

  static List<List<T>> _chunks<T>(List<T> values, int size) => [
    for (var i = 0; i < values.length; i += size)
      values.skip(i).take(size).toList(),
  ];

  static Future<Map<String, dynamic>> getPublicPlaylists({
    required int page,
    required int pageSize,
    String? search,
  }) => _pageCollection(
    collection: 'playlists',
    responseKey: 'playlists',
    page: page,
    pageSize: pageSize,
    search: search,
    publicOnly: true,
  );

  static Future<Map<String, dynamic>> getMyPlaylists({
    required String token,
    required int page,
    required int pageSize,
    String? search,
  }) => _pageCollection(
    collection: 'playlists',
    responseKey: 'playlists',
    page: page,
    pageSize: pageSize,
    search: search,
    ownerUid: _uid(token),
  );

  static Future<PlaylistModel> createPlaylist({
    required String token,
    required String name,
    required String visibility,
    PlatformFile? imageFile,
  }) async {
    final uid = _uid(token);
    final profile = await _db.collection('users').doc(uid).get();
    final userName =
        (profile.data()?['name'] as String?) ??
        _auth.currentUser?.displayName ??
        '';
    final image = imageFile == null
        ? null
        : await CloudinaryUploadService.uploadImage(imageFile);
    final ref = _db.collection('playlists').doc();
    await ref.set({
      'name': name.trim(),
      'nameLowercase': name.trim().toLowerCase(),
      'visibility': _normalizeVisibility(visibility),
      'userId': uid,
      'userName': userName,
      'imageUrl': image?.secureUrl ?? '',
      'cloudinaryPublicId': image?.publicId,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return PlaylistModel(
      id: ref.id,
      name: name.trim(),
      visibility: _normalizeVisibility(visibility),
      userId: uid,
      userName: userName,
      imageUrl: image?.secureUrl ?? '',
      createdAt: DateTime.now(),
    );
  }

  static Future<bool> addAudioToPlaylist({
    required String token,
    required String playlistId,
    required String audioId,
  }) async {
    final uid = _uid(token);
    for (final id in [playlistId, audioId]) {
      if (id.isEmpty || id.contains('/'))
        throw ArgumentError('Invalid playlist or song ID.');
    }
    final playlist = await _db.collection('playlists').doc(playlistId).get();
    if (!playlist.exists || playlist.data()?['userId'] != uid) {
      throw StateError('Select a playlist you own.');
    }
    final links = _db.collection('audioPlaylists');
    final membership = links
        .where('playlistId', isEqualTo: playlistId)
        .where('audioId', isEqualTo: audioId)
        .limit(1);
    const server = GetOptions(source: Source.server);
    if ((await membership.get(server)).docs.isNotEmpty) return false;
    final audio = await _db.collection('audios').doc(audioId).get(server);
    if (!audio.exists) throw StateError('Song no longer exists.');
    final position = await _nextPlaylistPosition(playlistId);
    try {
      await _db.runTransaction((transaction) async {
        final current = await transaction.get(playlist.reference);
        if (current.data()?['userId'] != uid)
          throw StateError('Playlist ownership changed.');
        transaction.set(links.doc('${playlistId}__$audioId'), {
          'playlistId': playlistId,
          'audioId': audioId,
          'createdAt': FieldValue.serverTimestamp(),
          'position': position,
        });
      });
    } on FirebaseException catch (error) {
      // A competing insert wins at the same ID. Rules forbid replacing createdAt.
      if (error.code == 'permission-denied' &&
          (await membership.get(server)).docs.isNotEmpty)
        return false;
      rethrow;
    }
    return true;
  }

  static Future<int> _nextPlaylistPosition(String playlistId) async {
    final relations = await _db
        .collection('audioPlaylists')
        .where('playlistId', isEqualTo: playlistId)
        .get();
    var highest = 0;
    for (final relation in relations.docs) {
      final position = relation.data()['position'];
      if (position is num && position.toInt() > highest) {
        highest = position.toInt();
      }
    }
    return highest + 1;
  }

  static Future<void> bulkAddAudioToPlaylist({
    required String token,
    required String playlistId,
    required List<String> audioIds,
  }) async {
    _uid(token);
    final uniqueAudioIds = audioIds.toSet().toList();
    final existingIds = <String>{};
    // Firestore currently caps whereIn filters at 30 values.
    for (final chunk in _chunks(uniqueAudioIds, 30)) {
      final existing = await _db
          .collection('audioPlaylists')
          .where('playlistId', isEqualTo: playlistId)
          .where('audioId', whereIn: chunk)
          .get();
      existingIds.addAll(
        existing.docs.map((doc) => doc.data()['audioId'] as String),
      );
    }
    final writes = uniqueAudioIds
        .where((audioId) => !existingIds.contains(audioId))
        .toList();
    if (writes.isEmpty) return;
    var position = await _nextPlaylistPosition(playlistId);
    // Keep each atomic batch under the security-rules document-access budget.
    for (final writeChunk in _chunks(writes, 10)) {
      final batch = _db.batch();
      for (final audioId in writeChunk) {
        batch.set(
          _db.collection('audioPlaylists').doc('${playlistId}__$audioId'),
          {
            'playlistId': playlistId,
            'audioId': audioId,
            'createdAt': FieldValue.serverTimestamp(),
            'position': position++,
          },
        );
      }
      await batch.commit();
    }
  }

  static Future<Map<String, dynamic>> getPlaylistDetails({
    String? token,
    required String playlistId,
    required int page,
    required int pageSize,
    String? search,
  }) async {
    final playlistDoc = await _db.collection('playlists').doc(playlistId).get();
    if (!playlistDoc.exists) throw StateError('Playlist not found.');
    final playlistData = Map<String, dynamic>.from(playlistDoc.data()!);
    playlistData['_id'] = playlistDoc.id;
    final created = _asDate(playlistData['createdAt']);
    if (created != null) playlistData['createdAt'] = created.toIso8601String();

    final relationQuery = _db
        .collection('audioPlaylists')
        .where('playlistId', isEqualTo: playlistId)
        .orderBy('createdAt', descending: true);
    final links = await relationQuery.get();
    final orderedLinks = links.docs.asMap().entries.toList()
      ..sort((left, right) {
        final leftData = left.value.data();
        final rightData = right.value.data();
        final leftPosition = leftData['position'];
        final rightPosition = rightData['position'];
        if (leftPosition is num && rightPosition is num) {
          final byPosition = leftPosition.compareTo(rightPosition);
          if (byPosition != 0) return byPosition;
        }
        final leftCreatedAt = _asDate(leftData['createdAt']);
        final rightCreatedAt = _asDate(rightData['createdAt']);
        if (leftCreatedAt != null && rightCreatedAt != null) {
          final byCreatedAt = leftCreatedAt.compareTo(rightCreatedAt);
          if (byCreatedAt != 0) return byCreatedAt;
        } else if (leftCreatedAt != null) {
          return -1;
        } else if (rightCreatedAt != null) {
          return 1;
        }
        return left.key.compareTo(right.key);
      });
    final ids = orderedLinks
        .map((entry) => entry.value.data()['audioId'] as String)
        .toList();
    final audioById = <String, Map<String, dynamic>>{};
    for (final chunk in _chunks(ids, 30)) {
      // Individual reads let Firestore authorize each track using its own
      // public/private visibility instead of rejecting a mixed-ID query.
      final snapshots = await Future.wait(
        chunk.map((id) => _db.collection('audios').doc(id).get()),
      );
      for (final doc in snapshots) {
        if (!doc.exists) continue;
        audioById[doc.id] = _documentMap(doc);
        _audioCache[doc.id] = AudioModel.fromJson(audioById[doc.id]!);
      }
    }
    var audios = ids
        .map((id) => audioById[id])
        .whereType<Map<String, dynamic>>()
        .toList();
    final term = search?.trim().toLowerCase() ?? '';
    if (term.isNotEmpty) {
      audios = audios
          .where(
            (audio) =>
                (audio['name'] as String? ?? '').toLowerCase().contains(term),
          )
          .toList();
    }
    final safePage = page < 1 ? 1 : page;
    final safeSize = pageSize.clamp(1, 100).toInt();
    final start = (safePage - 1) * safeSize;
    final pageItems = start >= audios.length
        ? <Map<String, dynamic>>[]
        : audios.skip(start).take(safeSize).toList();
    return {
      'playlist': playlistData,
      'audios': pageItems,
      'pagination': {
        'page': safePage,
        'pageSize': safeSize,
        'totalItems': audios.length,
        'totalPages': audios.isEmpty ? 1 : (audios.length / safeSize).ceil(),
      },
    };
  }

  static Future<PlaylistModel> updatePlaylist({
    required String token,
    required String playlistId,
    String? name,
    String? visibility,
    PlatformFile? imageFile,
    String? imageUrl,
  }) async {
    final uid = _uid(token);
    final ref = _db.collection('playlists').doc(playlistId);
    final existing = await ref.get();
    if (!existing.exists || existing.data()?['userId'] != uid) {
      throw StateError('Playlist not found or you do not own it.');
    }
    final updates = <String, dynamic>{
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (name != null) {
      updates['name'] = name.trim();
      updates['nameLowercase'] = name.trim().toLowerCase();
    }
    if (visibility != null)
      updates['visibility'] = _normalizeVisibility(visibility);
    if (imageUrl != null) updates['imageUrl'] = imageUrl;
    if (imageFile != null) {
      final image = await CloudinaryUploadService.uploadImage(imageFile);
      updates['imageUrl'] = image.secureUrl;
      updates['cloudinaryPublicId'] = image.publicId;
    }
    await ref.update(updates);
    final updated = {...existing.data()!, ...updates, '_id': playlistId};
    updated['createdAt'] = _asDate(existing.data()?['createdAt'])
        ?.toIso8601String();
    return PlaylistModel.fromJson(updated);
  }

  static Future<void> deletePlaylist({
    required String token,
    required String playlistId,
  }) async {
    final uid = _uid(token);
    final ref = _db.collection('playlists').doc(playlistId);
    final playlist = await ref.get();
    if (!playlist.exists || playlist.data()?['userId'] != uid) {
      throw StateError('Playlist not found or you do not own it.');
    }
    final links = await _db
        .collection('audioPlaylists')
        .where('playlistId', isEqualTo: playlistId)
        .get();
    for (final chunk in _chunks(links.docs, 400)) {
      final batch = _db.batch();
      for (final link in chunk) {
        batch.delete(link.reference);
      }
      await batch.commit();
    }
    await ref.delete();
  }

  static Future<void> removeAudioFromPlaylist({
    required String token,
    required String playlistId,
    required String audioId,
  }) async {
    _uid(token);
    final matches = await _db
        .collection('audioPlaylists')
        .where('playlistId', isEqualTo: playlistId)
        .where('audioId', isEqualTo: audioId)
        .get(const GetOptions(source: Source.server));
    for (final link in matches.docs) {
      await link.reference.delete();
    }
  }
}
