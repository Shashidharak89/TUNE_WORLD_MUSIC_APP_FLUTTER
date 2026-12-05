import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:tune_world/services/audio_handler.dart';
import 'package:tune_world/models/audio_model.dart';

class MemoryPlayer extends Fake implements AudioPlayer {
  final states = StreamController<PlayerState>.broadcast(sync: true);
  @override
  bool playing = false;
  @override
  Duration position = Duration.zero;
  @override
  Duration get bufferedPosition => position;
  @override
  double get speed => 1;
  @override
  ProcessingState get processingState => ProcessingState.ready;
  @override
  LoopMode get loopMode => LoopMode.off;
  @override
  Stream<PlayerState> get playerStateStream => states.stream;
  @override
  Stream<PlaybackEvent> get playbackEventStream => const Stream.empty();
  @override
  Stream<Duration?> get durationStream => const Stream.empty();
  @override
  Stream<LoopMode> get loopModeStream => const Stream.empty();
  @override
  Future<Duration?> setFilePath(
    String path, {
    Duration? initialPosition,
    bool preload = true,
    dynamic tag,
  }) async {
    position = Duration.zero;
    return const Duration(minutes: 3);
  }

  @override
  Future<void> play() async {
    playing = true;
    states.add(PlayerState(true, processingState));
  }

  @override
  Future<void> pause() async {
    playing = false;
    states.add(PlayerState(false, processingState));
  }

  @override
  Future<void> seek(Duration? value, {int? index}) async {
    position = value!;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('session transport mirrors play, pause and resume, and previous restarts after three seconds', () async {
    final engine = MemoryPlayer();
    final handler = TuneWorldAudioHandler(player: engine);
    handler.playlist.add(
      AudioModel(
        id: '1',
        name: 'Track',
        userId: 'u',
        audioUrl: 'file',
        thumbnailImageUrl: '',
        visibility: 'public',
      ),
    );
    await handler.play();
    expect(handler.playbackState.value.controls.map((c) => c.action), [
      MediaAction.skipToPrevious,
      MediaAction.pause,
      MediaAction.skipToNext,
    ]);
    await handler.seek(const Duration(seconds: 8));
    await handler.pause();
    expect(handler.playbackState.value.controls[1].action, MediaAction.play);
    await handler.play();
    expect(engine.position.inSeconds, 8);
    await handler.skipToPrevious();
    expect(engine.position, Duration.zero);
    await handler.onTaskRemoved();
    expect(engine.playing, true);
    await engine.states.close();
  });
  test('playlist and shuffled transport publish the actual track and previous history', () async {
    final player = MemoryPlayer();
    final handler = TuneWorldAudioHandler(player: player, recordSong: (_) {});
    final tracks = List.generate(
      3,
      (i) => AudioModel(
        id: '$i',
        name: 'Track $i',
        userId: 'u',
        userName: 'Artist',
        audioUrl: '/$i',
        thumbnailImageUrl: 'https://example.org/$i.jpg',
        duration: 180,
        visibility: 'public',
      ),
    );
    await handler.playTrack(
      tracks.first,
      queueList: tracks,
      source: 'My playlist',
    );
    await handler.skipToNext();
    final item = handler.mediaItem.value!;
    expect(item.title, 'Track 1');
    expect(item.artist, 'Artist');
    expect(item.artUri.toString(), tracks[1].thumbnailImageUrl);
    expect(item.duration, const Duration(minutes: 3));
    expect(item.displayDescription, 'My playlist');
    expect(handler.playbackState.value.queueIndex, 1);
    handler.toggleShuffle();
    await handler.skipToNext();
    expect(handler.currentIndex, isNot(1));
    await handler.skipToPrevious();
    expect(handler.mediaItem.value!.id, '1');
    await player.states.close();
  });
}
