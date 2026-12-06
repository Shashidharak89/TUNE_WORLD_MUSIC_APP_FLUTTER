import '../widgets/artwork_surface.dart';
import '../widgets/audio_tile_widget.dart';
import '../providers/auth_provider.dart';

import 'package:provider/provider.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;

import 'package:flutter/services.dart';

import 'package:flutter/material.dart';
import 'package:audio_service/audio_service.dart';

import '../services/audio_handler.dart';
import '../theme/app_theme.dart';

class PlayerScreen extends StatefulWidget {
  final TuneWorldAudioHandler audioHandler;

  const PlayerScreen({super.key, required this.audioHandler});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  TuneWorldAudioHandler get audioHandler => widget.audioHandler;
  final pages = PageController(initialPage: 1);
  bool settling = false;

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      extendBodyBehindAppBar: false,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
        ),
        title: const Text('Now Playing'),
        actions: [
          StreamBuilder(
            stream: audioHandler.mediaItem,
            builder: (context, snap) {
              final i = audioHandler.currentIndex;
              if (i < 0 || i >= audioHandler.playlist.length)
                return const SizedBox.shrink();
              return IconButton(
                tooltip: 'Song options',
                icon: const Icon(Icons.more_vert),
                onPressed: () {
                  AudioTileWidget(
                    audio: audioHandler.playlist[i],
                    audioHandler: audioHandler,
                    playlistId: audioHandler.sourcePlaylistId,
                    isPlaylistOwner:
                        audioHandler.currentInSource &&
                        audioHandler.sourceOwnerId != null &&
                        context.read<AuthProvider>().user?.id ==
                            audioHandler.sourceOwnerId,
                  ).showOptionsMenu(context, fromPlayer: true);
                },
              );
            },
          ),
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
        initialData: audioHandler.mediaItem.value,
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

          return NotificationListener<ScrollEndNotification>(
            onNotification: (event) {
              if (event.depth != 0 || settling || !pages.hasClients)
                return false;
              final page = pages.page!.round();
              if (page == 1) return false;
              settling = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted || !pages.hasClients) return;
                if (page == 2) {
                  audioHandler.skipToNext();
                } else {
                  audioHandler.previousTrack();
                }
                pages.jumpToPage(1);
                settling = false;
              });
              return false;
            },
            child: PageView.builder(
              controller: pages,
              itemCount: 3,
              itemBuilder: (context, page) {
                final index = page == 1
                    ? null
                    : audioHandler.previewIndex(page == 2);
                final queue = audioHandler.queue.value;
                final track = page == 1
                    ? mediaItem
                    : index != null && index < queue.length
                    ? queue[index]
                    : null;
                if (track == null)
                  return const Center(child: Icon(Icons.music_note));
                return IgnorePointer(
                  ignoring: page != 1,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ArtworkSurface(
                        uri: track.artUri,
                        child: const SizedBox.expand(),
                      ),
                      if (track.artUri != null)
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250),
                          layoutBuilder: (child, previous) => Stack(
                            fit: StackFit.expand,
                            children: [...previous, if (child != null) child],
                          ),
                          child: Opacity(
                            key: ValueKey(track.artUri),
                            opacity: .75,
                            child: Image.network(
                              track.artUri.toString(),
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.expand(),
                            ),
                          ),
                        ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black54,
                              Colors.transparent,
                              Colors.black87,
                              Colors.black,
                            ],
                            stops: [0, .35, .78, 1],
                          ),
                        ),
                      ),
                      SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            18,
                            kToolbarHeight,
                            18,
                            18,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              // Title & Artist
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    textAlign: TextAlign.left,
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
                                    track.artist ?? 'Tune World Artist',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      color: Colors.white60,
                                    ),
                                  ),
                                ],
                              ),

                              // Progress Bar & Duration Timers
                              StreamBuilder<Duration>(
                                stream: audioHandler.player.positionStream,
                                builder: (context, stateSnap) {
                                  final position =
                                      stateSnap.data ?? Duration.zero;
                                  final totalDuration =
                                      track.duration ?? Duration.zero;

                                  double maxVal = totalDuration.inMilliseconds
                                      .toDouble();
                                  double currentVal = position.inMilliseconds
                                      .toDouble();

                                  if (currentVal > maxVal) currentVal = maxVal;
                                  if (maxVal <= 0) maxVal = 1.0;

                                  return Column(
                                    children: [
                                      SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          activeTrackColor:
                                              AppTheme.primaryAccent,
                                          inactiveTrackColor: Colors.white12,
                                          thumbColor: AppTheme.primaryAccent,
                                          overlayColor: AppTheme.primaryAccent
                                              .withOpacity(0.2),
                                          trackHeight: 4,
                                        ),
                                        child: Slider(
                                          value: currentVal.clamp(0.0, maxVal),
                                          min: 0.0,
                                          max: maxVal,
                                          onChanged: (val) {
                                            audioHandler.seek(
                                              Duration(
                                                milliseconds: val.toInt(),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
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
                                  final playing =
                                      stateSnap.data?.playing ?? false;
                                  final isShuffle =
                                      stateSnap.data?.shuffleMode ==
                                      AudioServiceShuffleMode.all;

                                  return Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceEvenly,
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
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    !isShuffle
                                                        ? 'Random Shuffle Mode Enabled (Tracks played status)'
                                                        : 'Sequential Order Mode Enabled',
                                                  ),
                                                  duration: const Duration(
                                                    seconds: 1,
                                                  ),
                                                ),
                                              );
                                        },
                                      ),
                                      IconButton(
                                        tooltip: 'Smart Shuffle',
                                        icon: const Icon(Icons.auto_awesome),
                                        color: Colors.white70,
                                        onPressed: () =>
                                            audioHandler.startSmartShuffle(),
                                      ),
                                      // Previous Track
                                      IconButton(
                                        iconSize: 40,
                                        icon: const Icon(
                                          Icons.skip_previous_rounded,
                                          color: Colors.white,
                                        ),
                                        onPressed: () =>
                                            audioHandler.skipToPrevious(),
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
                                        onPressed: () =>
                                            audioHandler.skipToNext(),
                                      ),
                                      // Order / Repeat Mode Indicator
                                      IconButton(
                                        iconSize: 28,
                                        icon: Icon(
                                          Icons.repeat_one,
                                          color:
                                              stateSnap.data?.repeatMode ==
                                                  AudioServiceRepeatMode.one
                                              ? AppTheme.primaryAccent
                                              : Colors.white70,
                                        ),
                                        onPressed: () {
                                          audioHandler.setRepeatMode(
                                            audioHandler.player.loopMode ==
                                                    LoopMode.one
                                                ? AudioServiceRepeatMode.all
                                                : AudioServiceRepeatMode.one,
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
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
