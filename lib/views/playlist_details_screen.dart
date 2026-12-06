import '../widgets/tune_dialog.dart';

import 'dart:math';

import '../services/api_service.dart';
import '../models/audio_model.dart';
import '../widgets/liked_artwork.dart';
import '../widgets/artwork_surface.dart';
import '../widgets/mini_player_widget.dart';
import 'home_screen.dart';

import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import 'package:file_picker/file_picker.dart';

import '../models/playlist_model.dart';
import '../providers/auth_provider.dart';
import '../providers/playlist_provider.dart';
import '../services/audio_handler.dart';
import '../services/recent_activity.dart';
import '../services/file_picker_service.dart';
import '../theme/app_theme.dart';
import '../widgets/audio_tile_widget.dart';
import '../widgets/platform_file_image.dart';

class PlaylistDetailsScreen extends StatefulWidget {
  final String playlistId;
  final TuneWorldAudioHandler audioHandler;

  const PlaylistDetailsScreen({
    super.key,
    required this.playlistId,
    required this.audioHandler,
  });

  @override
  State<PlaylistDetailsScreen> createState() => _PlaylistDetailsScreenState();
}

class _PlaylistDetailsScreenState extends State<PlaylistDetailsScreen> {
  final _searchController = TextEditingController();
  bool _isMultiSelectMode = false;
  final Set<String> _selectedAudioIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDetails();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _bulkRemoveFromPlaylist(List<String> audioIds) async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final pProv = Provider.of<PlaylistProvider>(context, listen: false);

    if (!auth.isLoggedIn) return;

    for (final audioId in audioIds) {
      await pProv.removeAudioFromPlaylist(
        token: auth.token!,
        playlistId: widget.playlistId,
        audioId: audioId,
      );
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Removed ${audioIds.length} song(s) from playlist'),
        ),
      );
      setState(() {
        _isMultiSelectMode = false;
        _selectedAudioIds.clear();
      });
      _loadDetails(page: 1);
    }
  }

  void _showBulkAddToPlaylistDialog(List<String> audioIds) {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final pProv = Provider.of<PlaylistProvider>(context, listen: false);

    if (!auth.isLoggedIn) return;

    pProv.fetchMyPlaylists(token: auth.token!, page: 1, pageSize: 100);

    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Consumer<PlaylistProvider>(
          builder: (context, pProvider, _) {
            return SafeArea(
              child: Container(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Add ${audioIds.length} Song(s) to Playlist',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (pProvider.isLoadingMy)
                      const Center(
                        child: CircularProgressIndicator(
                          color: AppTheme.primaryAccent,
                        ),
                      )
                    else if (pProvider.myPlaylists.isEmpty)
                      const Center(
                        child: Text(
                          'No personal playlists found. Create one first!',
                          style: TextStyle(color: Colors.grey),
                        ),
                      )
                    else
                      Expanded(
                        child: ListView.builder(
                          itemCount: pProvider.myPlaylists.length,
                          itemBuilder: (context, index) {
                            final pl = pProvider.myPlaylists[index];
                            return ListTile(
                              leading: const Icon(
                                Icons.playlist_add,
                                color: AppTheme.primaryAccent,
                              ),
                              title: Text(
                                pl.name,
                                style: const TextStyle(color: Colors.white),
                              ),
                              subtitle: Text(
                                'Visibility: ${pl.visibility.toUpperCase()}',
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                              onTap: () async {
                                Navigator.pop(ctx);
                                final success = await pProvider
                                    .bulkAddAudioToPlaylist(
                                      token: auth.token!,
                                      playlistId: pl.id,
                                      audioIds: audioIds,
                                    );
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        success
                                            ? 'Added ${audioIds.length} track(s) to "${pl.name}"'
                                            : (pProvider.errorMessage ??
                                                  'Failed to add tracks to playlist'),
                                      ),
                                    ),
                                  );
                                  setState(() {
                                    _isMultiSelectMode = false;
                                    _selectedAudioIds.clear();
                                  });
                                }
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  bool get liked => widget.playlistId == ApiService.likedPlaylistId;
  Stream<List<AudioModel>>? likes;
  String? likesUid;
  bool searching = false;
  void _loadDetails({int page = 1}) {
    if (liked || !mounted) return;
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final playlistProv = Provider.of<PlaylistProvider>(context, listen: false);
    playlistProv
        .fetchPlaylistDetails(
          token: auth.token,
          playlistId: widget.playlistId,
          page: page,
          pageSize: 50,
          search: _searchController.text.trim(),
        )
        .then((_) {
          final playlist = playlistProv.currentPlaylist;
          if (mounted &&
              playlist?.id == widget.playlistId &&
              playlistProv.errorMessage == null) {
            RecentActivity.instance.record('playlists', playlist!.toJson());
          }
        });
  }

  void _showEditPlaylistDialog(BuildContext context, PlaylistModel playlist) {
    final nameController = TextEditingController(text: playlist.name);
    String visibility = playlist.visibility;
    PlatformFile? selectedCover;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return TuneDialog(
            backgroundColor: AppTheme.cardBg,
            title: const Text(
              'Edit Playlist',
              style: TextStyle(color: Colors.white),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameController,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Playlist Name',
                      labelStyle: const TextStyle(color: Colors.grey),
                      enabledBorder: OutlineInputBorder(
                        borderSide: const BorderSide(color: Colors.white24),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: const BorderSide(
                          color: AppTheme.primaryAccent,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: visibility,
                    dropdownColor: AppTheme.cardBg,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Visibility',
                      labelStyle: const TextStyle(color: Colors.grey),
                      enabledBorder: OutlineInputBorder(
                        borderSide: const BorderSide(color: Colors.white24),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: const BorderSide(
                          color: AppTheme.primaryAccent,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'public', child: Text('Public')),
                      DropdownMenuItem(
                        value: 'private',
                        child: Text('Private'),
                      ),
                      DropdownMenuItem(
                        value: 'unlisted',
                        child: Text('Unlisted'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) setState(() => visibility = val);
                    },
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final res = await FilePickerService.pickFiles(
                        type: FileType.image,
                      );
                      if (res.isNotEmpty) {
                        setState(() => selectedCover = res.first);
                      }
                    },

                    icon: const Icon(
                      Icons.image,
                      color: AppTheme.primaryAccent,
                    ),
                    label: Text(
                      selectedCover != null
                          ? selectedCover!.name
                          : 'Change Cover Image',
                      style: const TextStyle(color: Colors.white70),
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.white24),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  if (selectedCover != null) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: 90,
                        height: 90,
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: AppTheme.primaryAccent,
                            width: 1.5,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: PlatformFileImage(file: selectedCover!),
                            ),

                            Positioned(
                              top: 2,
                              right: 2,
                              child: GestureDetector(
                                onTap: () {
                                  setState(() {
                                    selectedCover = null;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: const BoxDecoration(
                                    color: Colors.redAccent,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.close,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'Cancel',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryAccent,
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  final auth = Provider.of<AuthProvider>(
                    context,
                    listen: false,
                  );
                  final pProv = Provider.of<PlaylistProvider>(
                    context,
                    listen: false,
                  );

                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Updating playlist...')),
                  );

                  final success = await pProv.updatePlaylist(
                    token: auth.token!,
                    playlistId: playlist.id,
                    name: nameController.text.trim(),
                    visibility: visibility,
                    imageFile: selectedCover,
                  );

                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          success
                              ? 'Playlist updated successfully!'
                              : (pProv.errorMessage ??
                                    'Failed to update playlist'),
                        ),
                      ),
                    );
                  }
                },
                child: const Text(
                  'Save Changes',
                  style: TextStyle(color: Colors.black),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _confirmDeletePlaylist(BuildContext context, PlaylistModel playlist) {
    showDialog(
      context: context,
      builder: (ctx) => TuneDialog(
        backgroundColor: AppTheme.cardBg,
        title: const Text(
          'Delete Playlist',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'Are you sure you want to permanently delete playlist "${playlist.name}"?',
          style: const TextStyle(color: Colors.grey),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () async {
              Navigator.pop(ctx);
              final auth = Provider.of<AuthProvider>(context, listen: false);
              final pProv = Provider.of<PlaylistProvider>(
                context,
                listen: false,
              );

              final success = await pProv.deletePlaylist(
                token: auth.token!,
                playlistId: playlist.id,
              );

              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      success
                          ? 'Playlist deleted successfully'
                          : (pProv.errorMessage ?? 'Failed to delete playlist'),
                    ),
                  ),
                );
                if (success) {
                  Navigator.pop(context);
                }
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context);
    final pProv = Provider.of<PlaylistProvider>(context);

    if (liked) {
      final uid = auth.user?.id;
      if (uid == null)
        return const Scaffold(
          body: Center(child: Text('Sign in to view Liked Songs')),
        );
      if (uid != likesUid) {
        likesUid = uid;
        likes = ApiService.likedTracks(uid);
      }
      RecentActivity.instance.record(
        'playlists',
        PlaylistModel(
          id: ApiService.likedPlaylistId,
          name: 'Liked Songs',
          visibility: 'private',
          userId: uid,
          userName: auth.user?.name,
          imageUrl: '',
        ).toJson(),
      );
      return StreamBuilder<List<AudioModel>>(
        key: ValueKey(uid),
        stream: likes,
        builder: (context, snapshot) {
          final all = snapshot.data ?? [];
          return _page(
            auth,
            pProv,
            PlaylistModel(
              id: widget.playlistId,
              name: 'Liked Songs',
              visibility: 'private',
              userId: uid,
              userName: auth.user?.name,
              imageUrl: '',
            ),
            all
                .where(
                  (a) => a.name.toLowerCase().contains(
                    _searchController.text.trim().toLowerCase(),
                  ),
                )
                .toList(),
            all.length,
            snapshot.connectionState == ConnectionState.waiting,
            snapshot.hasError ? 'Could not load liked songs' : null,
          );
        },
      );
    }
    return _page(
      auth,
      pProv,
      pProv.currentPlaylist,
      pProv.currentPlaylistAudios,
      pProv.songCount,
      pProv.isLoadingDetails,
      pProv.errorMessage,
    );
  }

  Widget _page(
    AuthProvider auth,
    PlaylistProvider pProv,
    PlaylistModel? playlist,
    List<AudioModel> songs,
    int count,
    bool loading,
    String? error,
  ) {
    final handler = widget.audioHandler;
    final ownerId = playlist?.userId;
    final search = _searchController.text.trim();
    final playlistId = widget.playlistId;
    Future<bool> more() async {
      if (pProv.currentPlaylist?.id != playlistId) return false;
      return pProv.loadMorePlaylistDetails(
        token: auth.token,
        playlistId: playlistId,
        search: search,
      );
    }

    return PopScope(
      canPop: !_isMultiSelectMode,
      onPopInvokedWithResult: (bool didPop, dynamic result) {
        if (didPop) return;
        if (_isMultiSelectMode) {
          setState(() {
            _isMultiSelectMode = false;
            _selectedAudioIds.clear();
          });
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xff121212),
        appBar: _isMultiSelectMode
            ? AppBar(
                backgroundColor: AppTheme.cardBg,
                leading: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () {
                    setState(() {
                      _isMultiSelectMode = false;
                      _selectedAudioIds.clear();
                    });
                  },
                ),
                title: Text(
                  '${_selectedAudioIds.length} Selected',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _selectedAudioIds.addAll(songs.map((a) => a.id));
                      });
                    },
                    child: const Text(
                      'Select All',
                      style: TextStyle(color: AppTheme.primaryAccent),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _selectedAudioIds.clear();
                      });
                    },
                    child: const Text(
                      'Deselect All',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
                ],
              )
            : null,
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MiniPlayerWidget(audioHandler: handler),
            NavigationBar(
              selectedIndex: 2,
              destinations: HomeScreen.destinations,
              onDestinationSelected: (i) {
                HomeScreen.openDestination(i);
                Navigator.popUntil(context, (r) => r.isFirst);
              },
            ),
          ],
        ),
        body: Builder(
          builder: (context) {
            if (loading) {
              return const Center(
                child: CircularProgressIndicator(color: AppTheme.primaryAccent),
              );
            }

            if (error != null && (liked || playlist?.id != playlistId)) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Text(
                    error,
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 16,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            if (playlist == null || playlist.id != playlistId)
              return const SizedBox.shrink();

            final isOwner = !liked && auth.user?.id == playlist.userId;
            final size = (MediaQuery.sizeOf(context).width * .6).clamp(
              140.0,
              260.0,
            );
            return Stack(
              children: [
                NestedScrollView(
                  headerSliverBuilder: (context, scrolled) => [
                    SliverAppBar(
                      pinned: true,
                      backgroundColor: const Color(0xff121212),
                      expandedHeight: size + 68,
                      title: scrolled ? Text(playlist.name) : null,
                      flexibleSpace: FlexibleSpaceBar(
                        collapseMode: CollapseMode.parallax,
                        background: ArtworkSurface(
                          uri: playlist.imageUrl.isEmpty
                              ? null
                              : Uri.tryParse(playlist.imageUrl),
                          fallback: liked
                              ? const Color(0xff503294)
                              : const Color(0xff33493f),
                          bottom: const Color(0xff121212),
                          child: SafeArea(
                            bottom: false,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: SizedBox.square(
                                  dimension: size,
                                  child: liked
                                      ? LikedArtwork(size: size)
                                      : playlist.imageUrl.isEmpty
                                      ? const ColoredBox(
                                          color: Color(0xff303030),
                                          child: Icon(
                                            Icons.queue_music,
                                            size: 76,
                                          ),
                                        )
                                      : Image.network(
                                          playlist.imageUrl,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              const Icon(
                                                Icons.queue_music,
                                                size: 76,
                                              ),
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              playlist.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              playlist.userName ?? 'Tune World',
                              style: const TextStyle(color: Color(0xffb3b3b3)),
                            ),
                            Text(
                              '$count ${count == 1 ? "song" : "songs"}',
                              style: const TextStyle(color: Colors.white60),
                            ),
                            StreamBuilder(
                              stream: handler.playbackState,
                              builder: (context, state) {
                                final active =
                                    handler.sourcePlaylistId == playlistId;
                                final playing =
                                    active &&
                                    handler.playbackState.value.playing;
                                void start(int i) => handler.playTrack(
                                  songs[i],
                                  source: playlist.name,
                                  playlistId: playlistId,
                                  ownerId: ownerId,
                                  queueList: songs,
                                  index: i,
                                  fetchMoreCallback: liked
                                      ? null
                                      : () async {
                                          final ok = await more();
                                          if (ok)
                                            handler.appendQueue(
                                              pProv.currentPlaylistAudios,
                                            );
                                          return ok;
                                        },
                                );
                                return Row(
                                  children: [
                                    IconButton(
                                      tooltip: 'Search playlist',
                                      icon: const Icon(Icons.search),
                                      onPressed: () => setState(
                                        () => searching = !searching,
                                      ),
                                    ),
                                    PopupMenuButton<String>(
                                      onSelected: (action) {
                                        if (action == 'edit')
                                          _showEditPlaylistDialog(
                                            context,
                                            playlist,
                                          );
                                        if (action == 'delete')
                                          _confirmDeletePlaylist(
                                            context,
                                            playlist,
                                          );
                                        if (action == 'details')
                                          showDialog(
                                            context: context,
                                            builder: (_) => TuneDialog(
                                              title: Text(playlist.name),
                                              content: Text(
                                                '${playlist.visibility} playlist · $count songs',
                                              ),
                                            ),
                                          );
                                      },
                                      itemBuilder: (_) => [
                                        const PopupMenuItem(
                                          value: 'details',
                                          child: Text('Playlist details'),
                                        ),
                                        if (isOwner)
                                          const PopupMenuItem(
                                            value: 'edit',
                                            child: Text('Edit playlist'),
                                          ),
                                        if (isOwner)
                                          const PopupMenuItem(
                                            value: 'delete',
                                            child: Text('Delete playlist'),
                                          ),
                                      ],
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      tooltip: 'Shuffle',
                                      icon: Icon(
                                        Icons.shuffle,
                                        color: handler.isShuffle
                                            ? Colors.greenAccent
                                            : Colors.white70,
                                      ),
                                      onPressed: songs.isEmpty
                                          ? null
                                          : () {
                                              handler.toggleShuffle();
                                              if (!active)
                                                start(
                                                  handler.isShuffle
                                                      ? Random().nextInt(
                                                          songs.length,
                                                        )
                                                      : 0,
                                                );
                                            },
                                    ),
                                    IconButton.filled(
                                      tooltip: playing
                                          ? 'Pause'
                                          : 'Play playlist',
                                      style: IconButton.styleFrom(
                                        backgroundColor: const Color(
                                          0xff1ed760,
                                        ),
                                        foregroundColor: Colors.black,
                                        fixedSize: const Size.square(56),
                                      ),
                                      iconSize: 34,
                                      icon: Icon(
                                        playing
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                      ),
                                      onPressed: songs.isEmpty
                                          ? null
                                          : () {
                                              if (active) {
                                                if (playing) {
                                                  handler.pause();
                                                } else {
                                                  handler.play();
                                                }
                                              } else {
                                                start(
                                                  handler.isShuffle
                                                      ? Random().nextInt(
                                                          songs.length,
                                                        )
                                                      : 0,
                                                );
                                              }
                                            },
                                    ),
                                  ],
                                );
                              },
                            ),
                            if (searching)
                              TextField(
                                controller: _searchController,
                                autofocus: true,
                                decoration: const InputDecoration(
                                  hintText: 'Search songs in playlist',
                                ),
                                onChanged: liked
                                    ? (_) => setState(() {})
                                    : null,
                                onSubmitted: (_) => _loadDetails(),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  body: songs.isEmpty
                      ? const Center(
                          child: Text(
                            'No songs found in this playlist',
                            style: TextStyle(color: Colors.grey),
                          ),
                        )
                      : ListView.builder(
                          itemCount: songs.length + 1,
                          padding: EdgeInsets.only(
                            bottom: _isMultiSelectMode ? 160 : 120,
                          ),
                          itemBuilder: (context, index) {
                            if (index == songs.length) {
                              // View More Button at bottom of list
                              if (!liked &&
                                  pProv.detailsPage < pProv.detailsTotalPages) {
                                return Padding(
                                  padding: const EdgeInsets.all(16.0),
                                  child: Center(
                                    child: ElevatedButton.icon(
                                      onPressed: pProv.isLoadingMoreDetails
                                          ? null
                                          : () {
                                              final auth =
                                                  Provider.of<AuthProvider>(
                                                    context,
                                                    listen: false,
                                                  );
                                              pProv.loadMorePlaylistDetails(
                                                token: auth.token,
                                                playlistId: widget.playlistId,
                                                search: _searchController.text
                                                    .trim(),
                                              );
                                            },
                                      icon: const Icon(
                                        Icons.expand_more,
                                        color: Colors.black,
                                      ),
                                      label: pProv.isLoadingMoreDetails
                                          ? const SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                color: Colors.black,
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Text(
                                              'View More Songs',
                                              style: TextStyle(
                                                color: Colors.black,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppTheme.primaryAccent,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 24,
                                          vertical: 12,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }
                              return const SizedBox(height: 80);
                            }

                            final song = songs[index];
                            return AudioTileWidget(
                              playlistName: playlist.name,
                              playlistOwnerId: ownerId,
                              onFetchMore: liked ? null : more,
                              audio: song,
                              audioHandler: widget.audioHandler,
                              playlistQueue: songs,
                              index: index,
                              playlistId: widget.playlistId,
                              isPlaylistOwner: isOwner,
                              isMultiSelectMode: _isMultiSelectMode,
                              isMultiSelected: _selectedAudioIds.contains(
                                song.id,
                              ),
                              onToggleSelect: () {
                                setState(() {
                                  if (_selectedAudioIds.contains(song.id)) {
                                    _selectedAudioIds.remove(song.id);
                                    if (_selectedAudioIds.isEmpty) {
                                      _isMultiSelectMode = false;
                                    }
                                  } else {
                                    _selectedAudioIds.add(song.id);
                                  }
                                });
                              },
                              onLongPress: () {
                                setState(() {
                                  _isMultiSelectMode = true;
                                  _selectedAudioIds.add(song.id);
                                });
                              },
                            );
                          },
                        ),
                ),
                if (_isMultiSelectMode)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.cardBg,
                        border: const Border(
                          top: BorderSide(color: Colors.white12),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.5),
                            blurRadius: 10,
                            offset: const Offset(0, -2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _selectedAudioIds.isEmpty
                                  ? null
                                  : () => _showBulkAddToPlaylistDialog(
                                      _selectedAudioIds.toList(),
                                    ),
                              icon: const Icon(
                                Icons.playlist_add,
                                color: Colors.black,
                              ),
                              label: const Text(
                                'Add to Playlist',
                                style: TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.primaryAccent,
                              ),
                            ),
                          ),
                          if (isOwner) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: _selectedAudioIds.isEmpty
                                    ? null
                                    : () => _bulkRemoveFromPlaylist(
                                        _selectedAudioIds.toList(),
                                      ),
                                icon: const Icon(
                                  Icons.playlist_remove,
                                  color: Colors.white,
                                ),
                                label: const Text(
                                  'Remove Selected',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.orangeAccent,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
