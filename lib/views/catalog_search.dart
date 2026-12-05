import 'package:provider/provider.dart';

import '../providers/playlist_provider.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/audio_handler.dart';
import '../models/audio_model.dart';
import '../models/playlist_model.dart';
import '../widgets/audio_tile_widget.dart';
import 'playlist_details_screen.dart';

class CatalogSearch extends StatefulWidget {
  final TuneWorldAudioHandler handler;
  const CatalogSearch({super.key, required this.handler});
  @override
  State<CatalogSearch> createState() => _CatalogSearchState();
}

class _CatalogSearchState extends State<CatalogSearch> {
  final input = TextEditingController();
  Timer? timer;
  int generation = 0;
  bool playlists = false, loading = false;
  List<Map<String, dynamic>> rows = [];
  String? error;
  void search() {
    timer?.cancel();
    final version = ++generation;
    final term = input.text.trim();
    setState(() {
      loading = term.isNotEmpty;
      error = null;
      rows = [];
    });
    if (term.isEmpty) return;
    timer = Timer(const Duration(milliseconds: 300), () async {
      try {
        final fetch = playlists
            ? ApiService.getPublicPlaylists
            : ApiService.getPublicAudios;
        final result = await fetch(page: 1, pageSize: 100, search: term);
        if (!mounted || version != generation) return;
        setState(() {
          rows = List<Map<String, dynamic>>.from(
            result[playlists ? 'playlists' : 'audios'],
          );
          loading = false;
        });
      } catch (_) {
        if (mounted && version == generation)
          setState(() {
            error = 'Could not load results';
            loading = false;
          });
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final songs = playlists
        ? <AudioModel>[]
        : rows.map(AudioModel.fromJson).toList();
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 16),
          TextField(
            style: const TextStyle(color: Colors.black),
            controller: input,
            onChanged: (_) => search(),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white,
              prefixIconColor: Colors.black,
              suffixIconColor: Colors.black,
              hintStyle: const TextStyle(
                color: Colors.black54,
                fontWeight: FontWeight.bold,
              ),
              hintText: 'What do you want to listen to?',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close),
                onPressed: () {
                  input.clear();
                  search();
                },
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final type in [false, true])
                ChoiceChip(
                  label: Text(type ? 'Playlists' : 'Songs'),
                  selected: playlists == type,
                  onSelected: (_) {
                    playlists = type;
                    search();
                  },
                ),
            ],
          ),
          if (loading) const LinearProgressIndicator(),
          if (error != null)
            TextButton(onPressed: search, child: Text('$error · Retry')),
          if (!loading &&
              error == null &&
              input.text.isNotEmpty &&
              rows.isEmpty)
            const Text('No matching titles'),
          Expanded(
            child: input.text.isEmpty
                ? Consumer<PlaylistProvider>(
                    builder: (context, library, _) {
                      final lists = library.publicPlaylists;
                      return GridView.builder(
                        padding: const EdgeInsets.only(top: 12, bottom: 90),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 230,
                              mainAxisExtent: 86,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                            ),
                        itemCount: lists.length,
                        itemBuilder: (context, i) {
                          final p = lists[i];
                          return Material(
                            color: const [
                              Color(0xff974375),
                              Color(0xff086852),
                              Color(0xff3c4797),
                              Color(0xff795295),
                            ][i % 4],
                            borderRadius: BorderRadius.circular(8),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => PlaylistDetailsScreen(
                                    playlistId: p.id,
                                    audioHandler: widget.handler,
                                  ),
                                ),
                              ),
                              child: Stack(
                                children: [
                                  if (p.imageUrl.isNotEmpty)
                                    Positioned(
                                      right: -6,
                                      bottom: -7,
                                      child: Transform.rotate(
                                        angle: .22,
                                        child: Image.network(
                                          p.imageUrl,
                                          width: 58,
                                          height: 58,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              const SizedBox.shrink(),
                                        ),
                                      ),
                                    ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      10,
                                      10,
                                      42,
                                      4,
                                    ),
                                    child: Text(
                                      p.name,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 90),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      if (!playlists)
                        return AudioTileWidget(
                          audio: songs[i],
                          audioHandler: widget.handler,
                          index: i,
                          playlistQueue: songs,
                        );
                      final p = PlaylistModel.fromJson(rows[i]);
                      return ListTile(
                        leading: const Icon(Icons.queue_music),
                        title: Text(p.name),
                        subtitle: Text(p.userName ?? ''),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PlaylistDetailsScreen(
                              playlistId: p.id,
                              audioHandler: widget.handler,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
