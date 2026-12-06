import 'artwork_surface.dart';

import 'package:flutter/material.dart';
import 'package:audio_service/audio_service.dart';

import '../services/audio_handler.dart';
import '../theme/app_theme.dart';
import '../views/player_screen.dart';

class MiniPlayerWidget extends StatefulWidget {
  final TuneWorldAudioHandler audioHandler;

  const MiniPlayerWidget({super.key, required this.audioHandler});

  @override
  State<MiniPlayerWidget> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayerWidget> {
  TuneWorldAudioHandler get audioHandler => widget.audioHandler;
  double distance = 0;
  double direction = 1;
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      initialData: audioHandler.mediaItem.value,
      builder: (context, snapshot) {
        final mediaItem = snapshot.data;
        if (mediaItem == null) return const SizedBox.shrink();

        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: ArtworkSurface(
              uri: mediaItem.artUri,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onHorizontalDragStart: (_) => distance = 0,
                    onHorizontalDragUpdate: (d) => distance += d.delta.dx,
                    onHorizontalDragEnd: (d) {
                      final velocity = d.primaryVelocity ?? 0;
                      if (velocity.abs() < 350 && distance.abs() < 36) return;
                      direction =
                          (velocity.abs() >= 350 ? velocity : distance) < 0
                          ? 1
                          : -1;
                      if (direction > 0) {
                        audioHandler.skipToNext();
                      } else {
                        audioHandler.previousTrack();
                      }
                    },
                    child: InkWell(
                      onTap: () {
                        final media = MediaQuery.of(context);
                        showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          showDragHandle: false,
                          constraints: BoxConstraints.tight(media.size),
                          shape: const RoundedRectangleBorder(),
                          builder: (_) => MediaQuery(
                            data: media,
                            child: PlayerScreen(audioHandler: audioHandler),
                          ),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            // Artwork Thumbnail
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 240),
                              switchInCurve: Curves.easeOutCubic,
                              transitionBuilder: (child, animation) =>
                                  SlideTransition(
                                    position: Tween(
                                      begin: Offset(
                                        child.key == ValueKey(mediaItem.id)
                                            ? direction
                                            : -direction,
                                        0,
                                      ),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: FadeTransition(
                                      opacity: animation,
                                      child: child,
                                    ),
                                  ),
                              child: ClipRRect(
                                key: ValueKey(mediaItem.id),
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  width: 48,
                                  height: 48,
                                  color: AppTheme.purpleAccent.withOpacity(0.3),
                                  child: mediaItem.artUri != null
                                      ? Image.network(
                                          mediaItem.artUri.toString(),
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              const Icon(
                                                Icons.music_note,
                                                color: AppTheme.primaryAccent,
                                              ),
                                        )
                                      : const Icon(
                                          Icons.music_note,
                                          color: AppTheme.primaryAccent,
                                        ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            // Title and Artist
                            Expanded(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 240),
                                child: Column(
                                  key: ValueKey(mediaItem.id),
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      mediaItem.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      mediaItem.artist ?? 'Tune World',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            // Play/Pause Button
                            StreamBuilder<PlaybackState>(
                              stream: audioHandler.playbackState,
                              builder: (context, stateSnap) {
                                final playing =
                                    stateSnap.data?.playing ?? false;
                                return IconButton(
                                  icon: Icon(
                                    playing
                                        ? Icons.pause_circle_filled
                                        : Icons.play_circle_fill,
                                    size: 36,
                                    color: AppTheme.primaryAccent,
                                  ),
                                  onPressed: () {
                                    if (playing) {
                                      audioHandler.pause();
                                    } else {
                                      audioHandler.play();
                                    }
                                  },
                                );
                              },
                            ),
                            // Skip Next Button
                            IconButton(
                              icon: const Icon(
                                Icons.skip_next_rounded,
                                color: Colors.white,
                                size: 28,
                              ),
                              onPressed: () {
                                audioHandler.skipToNext();
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  StreamBuilder<Duration>(
                    stream: audioHandler.player.positionStream,
                    builder: (context, state) {
                      final duration =
                          audioHandler.player.duration?.inMilliseconds ?? 0;
                      return LinearProgressIndicator(
                        minHeight: 2,
                        value: duration > 0
                            ? ((state.data?.inMilliseconds ?? 0) / duration)
                                  .clamp(0.0, 1.0)
                            : 0,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
