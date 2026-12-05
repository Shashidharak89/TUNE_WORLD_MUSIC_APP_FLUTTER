import 'package:just_audio/just_audio.dart' show LoopMode;

import 'dart:math' as math;

import '../widgets/artwork_surface.dart';

import 'package:flutter/material.dart';
import 'package:audio_service/audio_service.dart';

import '../services/audio_handler.dart';
import '../theme/app_theme.dart';

class PlayerScreen extends StatelessWidget {
  final TuneWorldAudioHandler audioHandler;

  const PlayerScreen({super.key, required this.audioHandler});

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Now Playing'),
        actions: [
          IconButton(
            tooltip: 'Play queue',
            icon: const Icon(Icons.queue_music),
            onPressed: () => showModalBottomSheet(
              context: context,
              showDragHandle: true,
              builder: (context) => StreamBuilder<List<MediaItem>>(
                stream: audioHandler.queue,
                initialData: audioHandler.queue.value,
                builder: (context, snapshot) {
                  final items = snapshot.data ?? [];
                  return ReorderableListView.builder(
                    onReorder: (from, to) {
                      audioHandler.editUpcoming(
                        from,
                        destination: to > from ? to - 1 : to,
                      );
                    },
                    itemCount: items.length,
                    itemBuilder: (context, index) => ListTile(
                      key: ValueKey(index),
                      trailing: index > audioHandler.currentIndex
                          ? IconButton(
                              tooltip: 'Remove from queue',
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: () => audioHandler.editUpcoming(index),
                            )
                          : null,
                      leading: Icon(
                        index == audioHandler.currentIndex
                            ? Icons.graphic_eq
                            : Icons.music_note,
                      ),
                      title: Text(items[index].title),
                      subtitle: Text(items[index].artist ?? ''),
                      onTap: () {
                        Navigator.pop(context);
                        audioHandler.skipToQueueItem(index);
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ],
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: StreamBuilder<MediaItem?>(
        stream: audioHandler.mediaItem,
        builder: (context, mediaSnap) {
          final mediaItem = mediaSnap.data;

          if (mediaItem == null) {
            return const Center(
              child: Text(
                'No audio selected',
                style: TextStyle(color: Colors.white70),
              ),
            );
          }

          return ArtworkSurface(
            uri: mediaItem.artUri,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  // Artwork Card / Vinyl Art
                  Container(
                    width: math.min(
                      MediaQuery.sizeOf(context).width * .84,
                      MediaQuery.sizeOf(context).height * .38,
                    ),
                    height: math.min(
                      MediaQuery.sizeOf(context).width * .84,
                      MediaQuery.sizeOf(context).height * .38,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.purpleAccent.withOpacity(0.4),
                          blurRadius: 25,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: mediaItem.artUri != null
                          ? Image.network(
                              mediaItem.artUri.toString(),
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: AppTheme.cardBg,
                                child: const Icon(
                                  Icons.music_note,
                                  size: 100,
                                  color: AppTheme.primaryAccent,
                                ),
                              ),
                            )
                          : Container(
                              color: AppTheme.cardBg,
                              child: const Icon(
                                Icons.music_note,
                                size: 100,
                                color: AppTheme.primaryAccent,
                              ),
                            ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Title & Artist
                  Column(
                    children: [
                      Text(
                        mediaItem.title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        mediaItem.artist ?? 'Tune World Artist',
                        style: const TextStyle(
                          fontSize: 16,
                          color: Colors.white60,
                        ),
                      ),
                    ],
                  ),

                  // Progress Bar & Duration Timers
                  StreamBuilder<PlaybackState>(
                    stream: audioHandler.playbackState,
                    builder: (context, stateSnap) {
                      final position =
                          stateSnap.data?.position ?? Duration.zero;
                      final totalDuration = mediaItem.duration ?? Duration.zero;

                      double maxVal = totalDuration.inMilliseconds.toDouble();
                      double currentVal = position.inMilliseconds.toDouble();

                      if (currentVal > maxVal) currentVal = maxVal;
                      if (maxVal <= 0) maxVal = 1.0;

                      return Column(
                        children: [
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              activeTrackColor: AppTheme.primaryAccent,
                              inactiveTrackColor: Colors.white12,
                              thumbColor: AppTheme.primaryAccent,
                              overlayColor: AppTheme.primaryAccent.withOpacity(
                                0.2,
                              ),
                              trackHeight: 4,
                            ),
                            child: Slider(
                              value: currentVal.clamp(0.0, maxVal),
                              min: 0.0,
                              max: maxVal,
                              onChanged: (val) {
                                audioHandler.seek(
                                  Duration(milliseconds: val.toInt()),
                                );
                              },
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _formatDuration(position),
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  _formatDuration(totalDuration),
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                  // Playback Control Buttons (Shuffle & Order Modes)
                  StreamBuilder<PlaybackState>(
                    stream: audioHandler.playbackState,
                    builder: (context, stateSnap) {
                      final playing = stateSnap.data?.playing ?? false;
                      final isShuffle =
                          stateSnap.data?.shuffleMode ==
                          AudioServiceShuffleMode.all;

                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          // Shuffle Mode Toggle
                          IconButton(
                            iconSize: 28,
                            icon: Icon(
                              Icons.shuffle_rounded,
                              color: isShuffle
                                  ? AppTheme.primaryAccent
                                  : Colors.white38,
                            ),
                            onPressed: () {
                              audioHandler.toggleShuffle();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    !isShuffle
                                        ? 'Random Shuffle Mode Enabled (Tracks played status)'
                                        : 'Sequential Order Mode Enabled',
                                  ),
                                  duration: const Duration(seconds: 1),
                                ),
                              );
                            },
                          ),
                          // Previous Track
                          IconButton(
                            iconSize: 40,
                            icon: const Icon(
                              Icons.skip_previous_rounded,
                              color: Colors.white,
                            ),
                            onPressed: () => audioHandler.skipToPrevious(),
                          ),
                          // Play / Pause
                          Container(
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: AppTheme.primaryGradient,
                            ),
                            child: IconButton(
                              iconSize: 48,
                              icon: Icon(
                                playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.black,
                              ),
                              onPressed: () {
                                if (playing) {
                                  audioHandler.pause();
                                } else {
                                  audioHandler.play();
                                }
                              },
                            ),
                          ),
                          // Next Track
                          IconButton(
                            iconSize: 40,
                            icon: const Icon(
                              Icons.skip_next_rounded,
                              color: Colors.white,
                            ),
                            onPressed: () => audioHandler.skipToNext(),
                          ),
                          // Order / Repeat Mode Indicator
                          IconButton(
                            iconSize: 28,
                            icon: Icon(
                              Icons.repeat_one,
                              color: isShuffle
                                  ? AppTheme.primaryAccent
                                  : Colors.white70,
                            ),
                            onPressed: () {
                              audioHandler.player.setLoopMode(
                                audioHandler.player.loopMode == LoopMode.one
                                    ? LoopMode.off
                                    : LoopMode.one,
                              );
                            },
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
