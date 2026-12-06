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

  // Callback to auto-fetch next page when end of current queue is reached
  Future<bool> Function()? onFetchMore;

  AudioPlayer get player => _player;
  List<AudioModel> get playlist => _playlist;
  int get currentIndex => _currentIndex;
  final _sourceTracks = <String>{};
  bool get currentInSource => _currentIndex >= 0 && _currentIndex < _playlist.length &&
      _sourceTracks.contains(_playlist[_currentIndex].id);
  String? sourcePlaylistId;
  String? sourceOwnerId;
  Timer? _sleepTimer;
  void setSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    if (minutes > 0) _sleepTimer = Timer(Duration(minutes: minutes), pause);
  }
  bool get isShuffle => _isShuffle;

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
    _playedIndices.clear();
    _shuffleHistory.clear();
    if (_isShuffle && _currentIndex >= 0 && _currentIndex < _playlist.length) {
      _playedIndices.add(_currentIndex);
      _shuffleHistory.add(_currentIndex);
    }
    _broadcastState();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    _isShuffle =
        (shuffleMode == AudioServiceShuffleMode.all ||
        shuffleMode == AudioServiceShuffleMode.group);
    _playedIndices.clear();
    _shuffleHistory.clear();
    if (_isShuffle && _currentIndex >= 0 && _currentIndex < _playlist.length) {
      _playedIndices.add(_currentIndex);
      _shuffleHistory.add(_currentIndex);
    }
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
    if (sourcePlaylistId != null) _sourceTracks.addAll(newAudios.map((song) => song.id));
    final known = _playlist.map((song) => song.id.isEmpty ? song.audioUrl : song.id).toSet();
    _playlist.addAll(newAudios.where((song) => known.add(song.id.isEmpty ? song.audioUrl : song.id)));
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
    if (!identical(queueList, _playlist)) {
      _sourceTracks.clear();
      if (playlistId != null) _sourceTracks.addAll((queueList ?? [audio]).map((song) => song.id));
      sourcePlaylistId = playlistId;
      sourceOwnerId = ownerId;
      _source = source ?? 'Library';
      _shuffleHistory.clear();
      _playedIndices.clear();
      onFetchMore = fetchMoreCallback;
    }

    if (queueList != null && queueList.isNotEmpty) {
      _playlist = List.from(queueList);
      _currentIndex =
          index ??
          _playlist.indexWhere(
            (item) =>
                (item.id.isNotEmpty && item.id == audio.id) ||
                (item.audioUrl.isNotEmpty && item.audioUrl == audio.audioUrl),
          );
      if (_currentIndex == -1) _currentIndex = 0;
    } else {
      _playlist = [audio];
      _currentIndex = 0;
    }

    if (_isShuffle) {
      _playedIndices.add(_currentIndex);
      if (_shuffleHistory.isEmpty || _shuffleHistory.last != _currentIndex) {
        _shuffleHistory.add(_currentIndex);
      }
    }

    _updateQueueItems();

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

    try {
      final url = currentAudio.audioUrl;
      if (url.startsWith('http://') || url.startsWith('https://')) {
        await _player.setUrl(url);
      } else {
        await _player.setFilePath(url);
      }
      _recordSong(currentAudio);
      await _player.play();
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
    final candidates = [
      for (var i = 0; i < _playlist.length; i++)
        if (i != _currentIndex && !_playedIndices.contains(i)) i,
    ];
    if (candidates.isEmpty && onFetchMore != null) return null;
    if (candidates.isEmpty) {
      candidates.addAll([
        for (var i = 0; i < _playlist.length; i++)
          if (i != _currentIndex || _playlist.length == 1) i,
      ]);
    }
    if (!candidates.contains(_shufflePreview)) {
      _shufflePreview = candidates[Random().nextInt(candidates.length)];
    }
    return _shufflePreview;
  }

  @override
  Future<void> skipToNext() async {
    if (_playlist.isEmpty) return;

    if (_isShuffle) {
      _playedIndices.add(_currentIndex);

      // Find all unplayed indices in current playlist
      List<int> unplayed = [];
      for (int i = 0; i < _playlist.length; i++) {
        if (!_playedIndices.contains(i)) {
          unplayed.add(i);
        }
      }

      if (unplayed.isNotEmpty) {
        unplayed.shuffle(Random());
        final nextIdx = unplayed.contains(_shufflePreview)
            ? _shufflePreview!
            : unplayed.first;
        _shufflePreview = null;
        _currentIndex = nextIdx;
        _playedIndices.add(_currentIndex);
        _shuffleHistory.add(_currentIndex);
        await playTrack(
          _playlist[_currentIndex],
          queueList: _playlist,
          index: _currentIndex,
        );
        return;
      } else {
        // All songs in queue played; check if more tracks can be fetched automatically
        if (onFetchMore != null) {
          final hasMore = await onFetchMore!();
          if (hasMore) {
            List<int> newUnplayed = [];
            for (int i = 0; i < _playlist.length; i++) {
              if (!_playedIndices.contains(i)) {
                newUnplayed.add(i);
              }
            }
            if (newUnplayed.isNotEmpty) {
              newUnplayed.shuffle(Random());
              final nextIdx = newUnplayed.first;
              _currentIndex = nextIdx;
              _playedIndices.add(_currentIndex);
              _shuffleHistory.add(_currentIndex);
              await playTrack(
                _playlist[_currentIndex],
                queueList: _playlist,
                index: _currentIndex,
              );
              return;
            }
          }
        }

        // Reset played cycle and pick a random next song
        _playedIndices.clear();
        _shuffleHistory.clear();
        List<int> allIndices = List.generate(_playlist.length, (i) => i);
        if (allIndices.length > 1) {
          allIndices.remove(_currentIndex);
        }
        allIndices.shuffle(Random());
        _currentIndex = allIndices.contains(_shufflePreview)
            ? _shufflePreview!
            : allIndices.first;
        _shufflePreview = null;
        _playedIndices.add(_currentIndex);
        _shuffleHistory.add(_currentIndex);
        await playTrack(
          _playlist[_currentIndex],
          queueList: _playlist,
          index: _currentIndex,
        );
        return;
      }
    } else {
      // Order mode: sequential playback (0 -> 1 -> 2 ...)
      if (_currentIndex < _playlist.length - 1) {
        _currentIndex++;
        await playTrack(
          _playlist[_currentIndex],
          queueList: _playlist,
          index: _currentIndex,
        );
      } else {
        if (onFetchMore != null) {
          final hasMore = await onFetchMore!();
          if (hasMore && _currentIndex < _playlist.length - 1) {
            _currentIndex++;
            await playTrack(
              _playlist[_currentIndex],
              queueList: _playlist,
              index: _currentIndex,
            );
            return;
          }
        }
        if (_playlist.isNotEmpty) {
          _currentIndex = 0;
          await playTrack(_playlist[0], queueList: _playlist, index: 0);
        }
      }
    }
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
      _shuffleHistory.removeLast(); // current track
      final prevIndex = _shuffleHistory.last;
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
      _player.setLoopMode(
        mode == AudioServiceRepeatMode.one
            ? LoopMode.one
            : mode == AudioServiceRepeatMode.none
            ? LoopMode.off
            : LoopMode.all,
      );

  @override
  Future<void> onTaskRemoved() async {
    if (!_player.playing) await stop();
  }
}
