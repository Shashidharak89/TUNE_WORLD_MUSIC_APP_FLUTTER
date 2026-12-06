import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';

import 'dart:math';
import 'dart:async';

import 'recent_activity.dart';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import '../models/audio_model.dart';

Future<AudioHandler> initAudioService() async {
  return await AudioService.init(
    builder: () => TuneWorldAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.tuneworld.app.channel.audio',
      androidNotificationChannelName: 'Tune World Music Playback',
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: false,
      androidNotificationIcon: 'drawable/ic_tune_notification',
      androidShowNotificationBadge: true,
    ),
  );
}

class TuneWorldAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  final AudioPlayer _player;
  final void Function(AudioModel) _recordSong;
  List<AudioModel> _playlist = [];
  int _currentIndex = -1;

  // Shuffle & Order Mode Management
  String _source = 'Library';
  bool _isShuffle = false;
  final Set<int> _playedIndices = {};
  final List<int> _shuffleHistory = [];
  final Map<String, List<String>> _orderCache = {};
  int? _historyCursor;
  bool _repeatAll = false;
  bool _smartShuffle = false;
  List<AudioModel>? Function(String source)? recommendationProvider;
  final Set<String> _hydratingSources = {};

  void setSmartShuffle(bool enabled) {
    _smartShuffle = enabled;
    if (enabled && _isShuffle) _insertRecommendations();
    _broadcastState();
  }

  void _insertRecommendations() {
    final recommendations = recommendationProvider?.call(_source) ?? const [];
    final known = _playlist.map((song) => song.id).toSet();
    final fresh = recommendations.where((song) => known.add(song.id)).toList();
    if (fresh.isEmpty) return;
    final insertion = _currentIndex + 1;
    _playlist.insertAll(insertion, fresh);
    _playedIndices
      ..clear()
      ..add(_currentIndex);
    _shuffleHistory
      ..clear()
      ..add(_currentIndex);
    _remainingIds = List.generate(_playlist.length, (index) => index)
      ..remove(_currentIndex);
    _fisherYates(_remainingIds);
    _updateQueueItems();
  }

  final _random = Random.secure();
  void _fisherYates<T>(List<T> values) {
    for (var i = values.length - 1; i > 0; i--) {
      final j = _random.nextInt(i + 1);
      final value = values[i];
      values[i] = values[j];
      values[j] = value;
    }
  }

  List<int> _remainingIds = [];
  List<String> get playedIds => _playedIndices
      .where((i) => i < _playlist.length)
      .map((i) => _playlist[i].id)
      .toList(growable: false);
  List<String> get remainingIds => _remainingIds
      .where((i) => i < _playlist.length)
      .map((i) => _playlist[i].id)
      .toList(growable: false);

  // Callback to auto-fetch next page when end of current queue is reached
  Future<bool> Function()? onFetchMore;

  AudioPlayer get player => _player;
  List<AudioModel> get playlist => _playlist;
  int get currentIndex => _currentIndex;
  final _sourceTracks = <String>{};
  bool get currentInSource =>
      _currentIndex >= 0 &&
      _currentIndex < _playlist.length &&
      _sourceTracks.contains(_playlist[_currentIndex].id);
  String? sourcePlaylistId;
  String? sourceOwnerId;
  Timer? _sleepTimer;
  void setSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    if (minutes > 0) _sleepTimer = Timer(Duration(minutes: minutes), pause);
  }

  bool get isShuffle => _isShuffle;
  String get source => _source;
  bool get repeatAll => _repeatAll;
  Future<void> _prepareUpcoming() async {
    if (_playlist.isEmpty) return;
    final upcoming = _isShuffle
        ? _remainingIds.take(5).toList()
        : List.generate(
            min(5, _playlist.length - _currentIndex - 1),
            (i) => _currentIndex + i + 1,
          );
    final ids = upcoming.map((i) => _playlist[i].id).toList();
    ApiService.cachedAudios(ids);
  }

  Future<void> _hydrateQueue(String playlistId, String name) async {
    try {
      final ids = playlistId == ApiService.likedPlaylistId
          ? await ApiService.eligibleAudioIds(
              ApiService.likedPlaylistId,
              token: FirebaseAuth.instance.currentUser?.uid,
            )
          : playlistId == 'catalog'
          ? await ApiService.eligibleAudioIds(
              'catalog',
              token: FirebaseAuth.instance.currentUser?.uid,
            )
          : await ApiService.eligiblePlaylistAudioIds(playlistId);
      final cached = await ApiService.getAudiosByIds(ids);
      final currentId = mediaItem.value?.id;
      final priorQueue = _playlist;
      final priorPlayed = _playedIndices
          .map((i) => i < priorQueue.length ? priorQueue[i].id : '')
          .toSet();
      final priorHistory = _shuffleHistory
          .map((i) => i < priorQueue.length ? priorQueue[i].id : '')
          .toList();
      final nextQueue = cached.toList();
      if (_isShuffle) _fisherYates(nextQueue);
      final selectedIndex = nextQueue.indexWhere(
        (song) => song.id == currentId,
      );
      if (selectedIndex < 0 || playlistId != sourcePlaylistId) return;
      _playlist = nextQueue;
      _currentIndex = selectedIndex;
      final mappedHistory = priorHistory
          .map((id) => nextQueue.indexWhere((song) => song.id == id))
          .where((i) => i >= 0)
          .toList();
      final playedIndices = <int>{
        selectedIndex,
        for (var i = 0; i < nextQueue.length; i++)
          if (priorPlayed.contains(nextQueue[i].id)) i,
      };
      _playedIndices
        ..clear()
        ..addAll(playedIndices);
      _shuffleHistory
        ..clear()
        ..addAll(mappedHistory);
      if (_shuffleHistory.isEmpty) _shuffleHistory.add(selectedIndex);
      _historyCursor = _shuffleHistory.length - 1;
      _remainingIds = List.generate(nextQueue.length, (i) => i)
        ..remove(selectedIndex);
      if (_isShuffle) _fisherYates(_remainingIds);
      _updateQueueItems();
      _prepareUpcoming();
      _persistState();
    } catch (_) {
      // The currently loaded queue remains playable if source hydration fails.
    } finally {
      _hydratingSources.remove(playlistId);
    }
  }

  Future<void> startSmartShuffle() async {
    if (!_isShuffle) toggleShuffle();
    setSmartShuffle(true);
    final catalogIds = await ApiService.eligibleAudioIds(
      'catalog',
      token: FirebaseAuth.instance.currentUser?.uid,
    );
    final candidates = await ApiService.getAudiosByIds(catalogIds);
    recommendationProvider = (_) => candidates;
    _insertRecommendations();
    await _persistState();
  }

  void stopAfterCurrentCycle() {
    _repeatAll = false;
    if (_player.loopMode == LoopMode.all) _player.setLoopMode(LoopMode.off);
  }

  TuneWorldAudioHandler({
    AudioPlayer? player,
    void Function(AudioModel)? recordSong,
  }) : _player = player ?? AudioPlayer(),
       _recordSong =
           recordSong ??
           ((song) {
             RecentActivity.instance.record('songs', song.toJson());
           }) {
    _initStreams();
  }

  void _initStreams() {
    _restoreState();
    // Listen to playback state changes from just_audio and update AudioService playbackState
    _player.playbackEventStream.listen((PlaybackEvent event) {
      _broadcastState();
    });

    _player.playerStateStream.listen((state) async {
      _broadcastState();
      if (state.processingState == ProcessingState.completed) {
        await skipToNext();
      }
    });

    _player.loopModeStream.listen((_) => _broadcastState());

    // Listen to duration updates
    _player.durationStream.listen((duration) {
      if (mediaItem.value != null && duration != null) {
        mediaItem.add(mediaItem.value!.copyWith(duration: duration));
      }
    });
  }

  void toggleShuffle() {
    _isShuffle = !_isShuffle;
    if (_currentIndex >= 0 && _currentIndex < _playlist.length) {
      _playedIndices.add(_currentIndex);
      if (_shuffleHistory.isEmpty || _shuffleHistory.last != _currentIndex)
        _shuffleHistory.add(_currentIndex);
    }
    _remainingIds = List.generate(_playlist.length, (i) => i)
      ..removeWhere((i) => _playedIndices.contains(i));
    if (_isShuffle) _fisherYates(_remainingIds);
    _persistState();
    _broadcastState();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    _isShuffle =
        (shuffleMode == AudioServiceShuffleMode.all ||
        shuffleMode == AudioServiceShuffleMode.group);
    if (_currentIndex >= 0 && _currentIndex < _playlist.length) {
      _playedIndices.add(_currentIndex);
      if (_shuffleHistory.isEmpty || _shuffleHistory.last != _currentIndex)
        _shuffleHistory.add(_currentIndex);
    }
    _remainingIds = List.generate(_playlist.length, (i) => i)
      ..removeWhere((i) => _playedIndices.contains(i));
    if (_isShuffle) _fisherYates(_remainingIds);
    _persistState();
    _broadcastState();
  }

  void _broadcastState() {
    final playing = _player.playing;
    final state = _player.processingState;

    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.setRepeatMode,
          MediaAction.stop,
          MediaAction.setShuffleMode,
        },
        androidCompactActionIndices: const [0, 1, 2],
        repeatMode: switch (_player.loopMode) {
          LoopMode.one => AudioServiceRepeatMode.one,
          LoopMode.all => AudioServiceRepeatMode.all,
          LoopMode.off => AudioServiceRepeatMode.none,
        },
        shuffleMode: _isShuffle
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        processingState: const {
          ProcessingState.idle: AudioProcessingState.idle,
          ProcessingState.loading: AudioProcessingState.loading,
          ProcessingState.buffering: AudioProcessingState.buffering,
          ProcessingState.ready: AudioProcessingState.ready,
          ProcessingState.completed: AudioProcessingState.completed,
        }[state]!,
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: _currentIndex,
      ),
    );
  }

  void editUpcoming(int index, {int? destination}) {
    if (index <= _currentIndex || index >= _playlist.length) return;
    if (destination != null &&
        (destination <= _currentIndex || destination >= _playlist.length))
      return;
    final song = _playlist.removeAt(index);
    if (destination != null) _playlist.insert(destination, song);
    _playedIndices.removeWhere((i) => i > _currentIndex);
    _shuffleHistory.removeWhere((i) => i > _currentIndex);
    _updateQueueItems();
  }

  Future<void> enqueue(AudioModel song, {bool next = false}) async {
    if (_playlist.isEmpty) {
      await playTrack(song);
      return;
    }
    _playlist.insert(next ? _currentIndex + 1 : _playlist.length, song);
    if (next) {
      _shufflePreview = _currentIndex + 1;
      _playedIndices.removeWhere((i) => i > _currentIndex);
      _shuffleHistory.removeWhere((i) => i > _currentIndex);
    }
    _updateQueueItems();
  }

  void appendQueue(List<AudioModel> newAudios) {
    if (sourcePlaylistId != null)
      _sourceTracks.addAll(newAudios.map((song) => song.id));
    final known = _playlist
        .map((song) => song.id.isEmpty ? song.audioUrl : song.id)
        .toSet();
    _playlist.addAll(
      newAudios.where(
        (song) => known.add(song.id.isEmpty ? song.audioUrl : song.id),
      ),
    );
    _updateQueueItems();
  }

  void _updateQueueItems() {
    final items = _playlist
        .map(
          (audio) => MediaItem(
            id: audio.id.isNotEmpty ? audio.id : audio.audioUrl,
            title: audio.name,
            artist: audio.userName ?? 'Tune World Artist',
            album: _source,
            artUri: audio.thumbnailImageUrl.isNotEmpty
                ? Uri.tryParse(audio.thumbnailImageUrl)
                : null,
            extras: {'url': audio.audioUrl},
          ),
        )
        .toList();

    queue.add(items);
  }

  Future<void> playTrack(
    AudioModel audio, {
    List<AudioModel>? queueList,
    int? index,
    Future<bool> Function()? fetchMoreCallback,
    String? source,
    String? playlistId,
    String? ownerId,
  }) async {
    if (queueList != null && queueList.isNotEmpty) {
      final changedSource =
          source != null &&
          (source != _source || playlistId != sourcePlaylistId);
      if (changedSource) {
        _sourceTracks.clear();
        _source = source;
        sourcePlaylistId = playlistId ?? 'catalog';
        sourceOwnerId = ownerId;
        onFetchMore = fetchMoreCallback;
        _playlist = List.from(queueList);
        _currentIndex =
            index ??
            max(0, _playlist.indexWhere((song) => song.id == audio.id));
        if (_currentIndex < 0) _currentIndex = 0;
        _playedIndices
          ..clear()
          ..add(_currentIndex);
        _shuffleHistory
          ..clear()
          ..add(_currentIndex);
        _historyCursor = 0;
        _remainingIds = List.generate(_playlist.length, (i) => i)
          ..remove(_currentIndex);
        if (_isShuffle) _fisherYates(_remainingIds);
        if (_isShuffle && _smartShuffle) _insertRecommendations();
      } else if (!identical(queueList, _playlist)) {
        _playlist = List.from(queueList);
        _currentIndex =
            index ??
            max(0, _playlist.indexWhere((song) => song.id == audio.id));
      } else {
        _currentIndex = index ?? _currentIndex;
      }
    } else {
      _source = source ?? 'Library';
      _playlist = [audio];
      _currentIndex = 0;
      _playedIndices
        ..clear()
        ..add(0);
      _shuffleHistory
        ..clear()
        ..add(0);
    }

    _sourceTracks.addAll(_playlist.map((song) => song.id));
    _updateQueueItems();
    _prepareUpcoming();
    _persistState();

    final currentAudio = _playlist[_currentIndex];

    // Create MediaItem for system notification controls
    final item = MediaItem(
      id: currentAudio.id.isNotEmpty ? currentAudio.id : currentAudio.audioUrl,
      title: currentAudio.name,
      displayTitle: currentAudio.name,
      displayDescription: _source,
      duration: currentAudio.duration == null
          ? null
          : Duration(milliseconds: (currentAudio.duration! * 1000).round()),
      displaySubtitle: currentAudio.userName ?? 'Tune World',
      artist: currentAudio.userName ?? 'Tune World Artist',
      album: _source,
      artUri: currentAudio.thumbnailImageUrl.isNotEmpty
          ? Uri.tryParse(currentAudio.thumbnailImageUrl)
          : null,
      extras: {'url': currentAudio.audioUrl},
    );

    mediaItem.add(item);

    if (sourcePlaylistId != null &&
        source != null &&
        _hydratingSources.add(sourcePlaylistId!)) {
      unawaited(_hydrateQueue(sourcePlaylistId!, source));
    }
    try {
      final url = currentAudio.audioUrl;
      if (url.startsWith('http://') || url.startsWith('https://')) {
        await _player.setUrl(url);
      } else {
        await _player.setFilePath(url);
      }
      await _player.play();
      _recordSong(currentAudio);
    } catch (e) {
      print('Audio playback error: $e');
    }
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    await _player.stop();
    mediaItem.add(null);
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> fastForward() async {
    final newPos = _player.position + const Duration(seconds: 10);
    await _player.seek(newPos);
  }

  @override
  Future<void> rewind() async {
    final newPos = _player.position - const Duration(seconds: 10);
    await _player.seek(newPos < Duration.zero ? Duration.zero : newPos);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index >= 0 && index < _playlist.length) {
      _currentIndex = index;
      await playTrack(
        _playlist[_currentIndex],
        queueList: _playlist,
        index: _currentIndex,
      );
    }
  }

  int? _shufflePreview;

  int? previewIndex(bool next) {
    if (_playlist.isEmpty) return null;
    if (!next) {
      if (_isShuffle && _shuffleHistory.length > 1) {
        return _shuffleHistory[_shuffleHistory.length - 2];
      }
      return (_currentIndex - 1) % _playlist.length;
    }
    if (!_isShuffle) {
      if (_currentIndex == _playlist.length - 1 && onFetchMore != null)
        return null;
      return (_currentIndex + 1) % _playlist.length;
    }
    if (_remainingIds.isEmpty) return null;
    return _remainingIds.first;
  }

  @override
  Future<void> skipToNext() async {
    if (_playlist.isEmpty) return;

    final repeatMode = _player.loopMode;
    if (repeatMode == LoopMode.one) {
      await _player.seek(Duration.zero);
      await _player.play();
      return;
    }
    if (_isShuffle) {
      if (_remainingIds.isEmpty && _repeatAll) {
        _playedIndices.clear();
        _remainingIds = List.generate(_playlist.length, (i) => i)
          ..remove(_currentIndex);
        _fisherYates(_remainingIds);
      }
      if (_remainingIds.isEmpty) return;
      final next = _remainingIds.removeAt(0);
      _currentIndex = next;
      _playedIndices.add(_currentIndex);
      await playTrack(_playlist[next], queueList: _playlist, index: next);
      if (_shuffleHistory.isEmpty || _shuffleHistory.last != next) _shuffleHistory.add(next);
      _historyCursor = _shuffleHistory.length - 1;
      _persistState();
      return;
    }
    if (_currentIndex < _playlist.length - 1) {
      _playedIndices.add(_currentIndex);
      _currentIndex++;
      await playTrack(
        _playlist[_currentIndex],
        queueList: _playlist,
        index: _currentIndex,
      );
      _persistState();
    } else if (_repeatAll && _playlist.isNotEmpty) {
      _playedIndices.add(_currentIndex);
      _currentIndex = 0;
      await playTrack(_playlist.first, queueList: _playlist, index: 0);
      _persistState();
    } else if (onFetchMore != null && await onFetchMore!()) {
      _currentIndex++;
      await playTrack(
        _playlist[_currentIndex],
        queueList: _playlist,
        index: _currentIndex,
      );
    }
  }

  Future<void> _applyRepeatMode(AudioServiceRepeatMode mode) async {
    _repeatAll = mode == AudioServiceRepeatMode.all;
    await _player.setLoopMode(
      mode == AudioServiceRepeatMode.one ? LoopMode.one : LoopMode.off,
    );
    _persistState();
    _broadcastState();
  }

  Future<void> _persistState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'playback.state',
      jsonEncode({
        'ids': _playlist.map((song) => song.id).toList(),
        'source': _source,
        'current': _currentIndex,
        'shuffle': _isShuffle,
        'played': _playedIndices.toList(),
        'remaining': _remainingIds,
        'history': _shuffleHistory,
        'historyCursor': _historyCursor,
        'repeat': _repeatAll,
        'smart': _smartShuffle,
      }),
    );
  }

  Future<void> _restoreState() async {
    if (_player.playing || _playlist.isNotEmpty) return;
    if (Firebase.apps.isEmpty) return;
    if (FirebaseAuth.instance.currentUser == null) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('playback.state');
    if (raw == null) return;
    final state = jsonDecode(raw) as Map<String, dynamic>;
    final ids = List<String>.from(state['ids'] ?? []);
    final restored = await ApiService.getAudiosByIds(ids);
    if (restored.isEmpty) return;
    _playlist = restored;
    _source = state['source'] ?? 'Library';
    _currentIndex = (state['current'] as int? ?? 0).clamp(
      0,
      restored.length - 1,
    );
    _isShuffle = state['shuffle'] == true;
    _playedIndices.addAll(List<int>.from(state['played'] ?? []));
    _remainingIds = List<int>.from(state['remaining'] ?? [])
        .where((i) => i < restored.length)
        .toList();
    _shuffleHistory.addAll(
      List<int>.from(state['history'] ?? []).where((i) => i < restored.length),
    );
    _repeatAll = state['repeat'] == true;
    _smartShuffle = state['smart'] == true;
    _historyCursor =
        state['historyCursor'] as int? ??
        (_shuffleHistory.isEmpty ? 0 : _shuffleHistory.length - 1);
    await _player.setLoopMode(_repeatAll ? LoopMode.all : LoopMode.off);
    await playTrack(
      _playlist[_currentIndex],
      queueList: _playlist,
      index: _currentIndex,
    );
    await _player.pause();
  }

  @override
  Future<void> skipToPrevious() async {
    if (_playlist.isEmpty) return;
    if (_player.position > const Duration(seconds: 3))
      return seek(Duration.zero);
    await previousTrack();
  }

  Future<void> previousTrack() async {
    if (_playlist.isEmpty) return;
    if (_isShuffle && _shuffleHistory.length > 1) {
      _historyCursor ??= _shuffleHistory.length - 1;
      if (_historyCursor! <= 0) return;
      _historyCursor = _historyCursor! - 1;
      final prevIndex = _shuffleHistory[_historyCursor!];
      _currentIndex = prevIndex;
      await playTrack(
        _playlist[_currentIndex],
        queueList: _playlist,
        index: _currentIndex,
      );
    } else {
      // Order mode
      if (_currentIndex > 0) {
        _currentIndex--;
        await playTrack(
          _playlist[_currentIndex],
          queueList: _playlist,
          index: _currentIndex,
        );
      } else if (_playlist.isNotEmpty) {
        _currentIndex = _playlist.length - 1;
        await playTrack(
          _playlist[_currentIndex],
          queueList: _playlist,
          index: _currentIndex,
        );
      }
    }
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode mode) =>
      _applyRepeatMode(mode);

  @override
  Future<void> onTaskRemoved() async {
    if (!_player.playing) await stop();
  }
}
