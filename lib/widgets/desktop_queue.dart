import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import '../services/audio_handler.dart';
import 'artwork_surface.dart';

class DesktopQueue extends StatelessWidget {
  final TuneWorldAudioHandler handler;
  const DesktopQueue({super.key, required this.handler});
  @override
  Widget build(BuildContext context) => StreamBuilder<MediaItem?>(
    stream: handler.mediaItem,
    initialData: handler.mediaItem.value,
    builder: (context, current) {
      final track = current.data;
      if (track == null) return const SizedBox.shrink();
      return SizedBox(
        width: 280,
        child: ArtworkSurface(
          uri: track.artUri,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Now playing',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                AspectRatio(
                  aspectRatio: 1,
                  child: track.artUri == null
                      ? const Icon(Icons.album, size: 72)
                      : Image.network(
                          track.artUri.toString(),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.album, size: 72),
                        ),
                ),
                const SizedBox(height: 16),
                Text(
                  track.title,
                  maxLines: 2,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                Text(track.artist ?? ''),
                const Divider(height: 32),
                Text('Up next', style: Theme.of(context).textTheme.titleMedium),
                Expanded(
                  child: StreamBuilder<List<MediaItem>>(
                    stream: handler.queue,
                    initialData: handler.queue.value,
                    builder: (context, snapshot) {
                      final items = snapshot.data ?? [];
                      final first = (handler.currentIndex + 1).clamp(
                        0,
                        items.length,
                      );
                      return ListView.builder(
                        itemCount: items.length - first,
                        itemBuilder: (context, i) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            items[first + i].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => handler.skipToQueueItem(first + i),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
